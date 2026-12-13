// Cloudflare Worker for pisco.lol: serves edge-cached GitHub tracker sync
// and public Steam Store metadata alongside static HTML/CSS/JS/WASM assets.

const ALLOWED_BRANCHES = new Set(["Pisco_Stable", "Pisco_unstable"]);
const STACK_REPOS = [
  "pisco",
  "shochu",
  "bitters",
  "tonic",
  "coupe",
  "potato",
  "tumbler",
];

function jsonResponse(payload, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "GET, OPTIONS",
      "access-control-allow-headers": "content-type",
      ...extraHeaders,
    },
  });
}

function stripMarkdown(value) {
  return value
    .replace(/\*\*/g, "")
    .replace(/`/g, "")
    .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
    .trim();
}

function inferApi(engineCell) {
  if (/D3D12/i.test(engineCell)) return "D3D12";
  if (/D3D11/i.test(engineCell)) return "D3D11";
  if (/OpenGL/i.test(engineCell)) return "OpenGL";
  if (/D3D9/i.test(engineCell)) return "D3D9";
  if (/Vulkan/i.test(engineCell)) return "Vulkan";
  return "Other";
}

function parseSupportedGamesMarkdown(markdown) {
  const games = [];
  const roadmap = [];
  const lines = markdown.split(/\r?\n/);

  let inTable = false;
  let inRoadmap = false;

  for (const rawLine of lines) {
    const line = rawLine.trim();

    if (line.startsWith("## Tracked Titles")) {
      inTable = true;
      inRoadmap = false;
      continue;
    }
    if (line.startsWith("## Planned Roadmap")) {
      inTable = false;
      inRoadmap = true;
      continue;
    }
    if (line.startsWith("## ") && inRoadmap) {
      inRoadmap = false;
      continue;
    }

    if (inTable && line.startsWith("|")) {
      if (line.startsWith("| Game |") || line.startsWith("| :---")) {
        continue;
      }
      const cells = line
        .split("|")
        .slice(1, -1)
        .map((c) => stripMarkdown(c));
      if (cells.length >= 5 && /^\d+$/.test(cells[1])) {
        games.push({
          title: cells[0],
          appid: cells[1],
          engine: cells[2],
          api: inferApi(cells[2]),
          status: cells[3],
          notes: cells[4],
        });
      }
    }

    if (inRoadmap && line.length > 0 && !line.startsWith("#")) {
      const re = /`([^`]+)`\s*\(`(\d+)`\)/g;
      let match;
      while ((match = re.exec(line)) !== null) {
        roadmap.push({
          title: match[1].trim(),
          appid: match[2].trim(),
        });
      }
    }
  }

  return { games, roadmap };
}

async function fetchRepoSummary(repo) {
  const res = await fetch(`https://api.github.com/repos/buntatoes/${repo}`, {
    headers: {
      accept: "application/vnd.github+json",
      "user-agent": "pisco.lol-edge-worker",
    },
  });
  if (!res.ok) {
    return { name: repo, ok: false };
  }
  const data = await res.json();
  return {
    name: data.name || repo,
    ok: true,
    stars: data.stargazers_count || 0,
    pushedAt: data.pushed_at || null,
    defaultBranch: data.default_branch || null,
    language: data.language || null,
    url: data.html_url || `https://github.com/buntatoes/${repo}`,
  };
}

async function handleTracker(request, url, ctx) {
  const branchParam = url.searchParams.get("branch") || "Pisco_Stable";
  const branch = ALLOWED_BRANCHES.has(branchParam) ? branchParam : "Pisco_Stable";
  const bypass = url.searchParams.get("refresh") === "1";

  const cache = caches.default;
  const cacheKey = new Request(`https://pisco.lol/__edge_cache/tracker/${branch}`);
  if (!bypass) {
    const cached = await cache.match(cacheKey);
    if (cached) {
      const hit = new Response(cached.body, cached);
      hit.headers.set("x-cache", "HIT");
      hit.headers.set("x-edge-colo", request.cf?.colo || "EDGE");
      return hit;
    }
  }

  const mdUrl = `https://raw.githubusercontent.com/buntatoes/pisco/${branch}/docs/SUPPORTED_GAMES.md`;
  const [mdRes, stack] = await Promise.all([
    fetch(mdUrl, { headers: { "user-agent": "pisco.lol-edge-worker" } }),
    Promise.all(STACK_REPOS.map(fetchRepoSummary)),
  ]);

  if (!mdRes.ok) {
    return jsonResponse(
      {
        ok: false,
        error: `GitHub upstream returned ${mdRes.status}`,
        branch,
        colo: request.cf?.colo || "EDGE",
      },
      502
    );
  }

  const markdown = await mdRes.text();
  const parsed = parseSupportedGamesMarkdown(markdown);
  const body = {
    ok: true,
    source: "github-live",
    branch,
    colo: request.cf?.colo || "EDGE",
    syncedAt: new Date().toISOString(),
    games: parsed.games,
    roadmap: parsed.roadmap,
    stack,
  };

  const res = jsonResponse(body, 200, {
    "cache-control": "public, max-age=300",
    "x-cache": "MISS",
    "x-edge-colo": request.cf?.colo || "EDGE",
  });

  ctx.waitUntil(cache.put(cacheKey, res.clone()));
  return res;
}

async function handleSteamApp(request, appid, ctx) {
  if (!/^\d{1,10}$/.test(appid)) {
    return jsonResponse({ ok: false, error: "Invalid Steam AppID" }, 400);
  }

  const cache = caches.default;
  const cacheKey = new Request(`https://pisco.lol/__edge_cache/steam/${appid}`);
  const cached = await cache.match(cacheKey);
  if (cached) {
    const hit = new Response(cached.body, cached);
    hit.headers.set("x-cache", "HIT");
    return hit;
  }

  const upstream = `https://store.steampowered.com/api/appdetails?appids=${appid}&l=english`;
  const res = await fetch(upstream, {
    headers: { "user-agent": "pisco.lol-edge-worker" },
  });

  if (!res.ok) {
    return jsonResponse({ ok: false, error: `Steam returned ${res.status}` }, 502);
  }

  const raw = await res.json();
  const entry = raw && raw[appid];
  if (!entry || !entry.success || !entry.data) {
    return jsonResponse({ ok: false, appid, found: false }, 404);
  }

  const d = entry.data;
  const payload = {
    ok: true,
    found: true,
    appid,
    name: d.name || "",
    shortDescription: d.short_description || "",
    headerImage: d.header_image || "",
    developers: Array.isArray(d.developers) ? d.developers : [],
    publishers: Array.isArray(d.publishers) ? d.publishers : [],
    releaseDate: d.release_date?.date || "",
    platforms: d.platforms || {},
    genres: Array.isArray(d.genres) ? d.genres.map((g) => g.description) : [],
  };

  const out = jsonResponse(payload, 200, {
    "cache-control": "public, max-age=86400",
    "x-cache": "MISS",
    "x-edge-colo": request.cf?.colo || "EDGE",
  });

  ctx.waitUntil(cache.put(cacheKey, out.clone()));
  return out;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS" && url.pathname.startsWith("/api/")) {
      return new Response(null, {
        status: 204,
        headers: {
          "access-control-allow-origin": "*",
          "access-control-allow-methods": "GET, OPTIONS",
          "access-control-allow-headers": "content-type",
        },
      });
    }

    if (url.pathname === "/api/health") {
      return jsonResponse({
        ok: true,
        domain: "pisco.lol",
        runtime: "cloudflare-workers",
        colo: request.cf?.colo || "EDGE",
        country: request.cf?.country || null,
        timestamp: new Date().toISOString(),
      });
    }

    if (url.pathname === "/api/tracker") {
      return handleTracker(request, url, ctx);
    }

    if (url.pathname.startsWith("/api/steam/")) {
      const appid = url.pathname.slice("/api/steam/".length).replace(/\/+$/, "");
      return handleSteamApp(request, appid, ctx);
    }

    return env.ASSETS.fetch(request);
  },
};
