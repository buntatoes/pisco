(function () {
  "use strict";

  const DATA = window.PISCO_DATA;
  const encoder = new TextEncoder();

  const state = {
    games: DATA.games.map((g) => ({ ...g })),
    roadmap: DATA.roadmap.map((r) => ({ ...r })),
    stack: DATA.stack.map((s) => ({ ...s })),
    stackMeta: {},
    statusFilter: "all",
    apiFilter: "all",
    searchQuery: "",
    branch: "Pisco_Stable",
    wasm: null,
    activeFlags: new Set(
      DATA.launchFlags.filter((f) => f.defaultOn).map((f) => f.key)
    ),
    fpsLimit: "60",
  };

  const els = {
    edgePill: document.getElementById("edge-pill"),
    edgeLabel: document.getElementById("edge-label"),
    themeToggle: document.getElementById("theme-toggle"),
    kpiTracked: document.getElementById("kpi-tracked"),
    kpiPlayable: document.getElementById("kpi-playable"),
    kpiProgress: document.getElementById("kpi-progress"),
    kpiRoadmap: document.getElementById("kpi-roadmap"),
    visibleCount: document.getElementById("visible-count"),
    branchSelect: document.getElementById("branch-select"),
    syncBtn: document.getElementById("sync-btn"),
    statusFilters: document.getElementById("status-filters"),
    apiFilter: document.getElementById("api-filter"),
    gameSearch: document.getElementById("game-search"),
    gamesTbody: document.getElementById("games-tbody"),
    roadmapCount: document.getElementById("roadmap-count"),
    roadmapGrid: document.getElementById("roadmap-grid"),
    regressCount: document.getElementById("regress-count"),
    regressGrid: document.getElementById("regress-grid"),
    stackGrid: document.getElementById("stack-grid"),
    flagsList: document.getElementById("flags-list"),
    launchCmdOut: document.getElementById("launch-cmd-out"),
    launchJsonOut: document.getElementById("launch-json-out"),
    copyLaunchBtn: document.getElementById("copy-launch-btn"),
    copyJsonBtn: document.getElementById("copy-json-btn"),
    logInput: document.getElementById("log-input"),
    logFileInput: document.getElementById("log-file-input"),
    logMetrics: document.getElementById("log-metrics"),
    logVerdict: document.getElementById("log-verdict"),
    drawerBackdrop: document.getElementById("drawer-backdrop"),
    drawer: document.getElementById("game-drawer"),
    drawerEyebrow: document.getElementById("drawer-eyebrow"),
    drawerTitle: document.getElementById("drawer-title"),
    drawerBody: document.getElementById("drawer-body"),
    drawerClose: document.getElementById("drawer-close"),
    drawerSteamLink: document.getElementById("drawer-steam-link"),
    drawerSteamDbLink: document.getElementById("drawer-steamdb-link"),
    drawerIssueLink: document.getElementById("drawer-issue-link"),
  };

  function escapeHtml(text) {
    return String(text)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function statusClass(status) {
    const s = String(status).toLowerCase();
    if (s.includes("playable")) return "playable";
    if (s.includes("condition")) return "conditions";
    if (s.includes("planned")) return "planned";
    if (s.includes("broken") || s.includes("not supported") || s.includes("unsupported")) return "broken";
    return "progress";
  }

  function writeUtf8ToWasm(str, ptr, cap) {
    if (!state.wasm) return 0;
    const bytes = encoder.encode(str);
    const len = Math.min(bytes.length, cap);
    const mem = new Uint8Array(state.wasm.memory.buffer, ptr, len);
    mem.set(bytes.subarray(0, len));
    return len;
  }

  function wasmScoreMatch(query, text) {
    const q = query.trim();
    if (!q) return 1;
    if (!state.wasm) {
      return text.toLowerCase().includes(q.toLowerCase()) ? 500 : -1;
    }
    const { exports } = state.wasm;
    const qLen = writeUtf8ToWasm(q, exports.get_query_ptr(), exports.get_query_cap());
    const tLen = writeUtf8ToWasm(text, exports.get_input_ptr(), exports.get_input_cap());
    return exports.score_match(qLen, tLen);
  }

  function jsAnalyzeLogFallback(text) {
    const lines = text ? text.split(/\r?\n/) : [];
    let errors = 0;
    let stubs = 0;
    let bitters = 0;
    let shochu = 0;
    let audio = 0;
    let maxFrame = 0;
    for (const line of lines) {
      const low = line.toLowerCase();
      if (/shochu-seh: unhandled|segmentation fault|panic:|fatal|err:|error:|rendertexture\.create failed|getaddrinfo\(\) thread failed/.test(low)) errors++;
      if (/fixme:|notimplementedexception|unimplemented|stub/.test(low)) stubs++;
      if (/bitters|vkcreateswapchain|spir-v|dxgi|radv/.test(low)) bitters++;
      if (/shochu|swapbuffers|createwglcontext|ntdll/.test(low)) shochu++;
      if (/wasapi|tonic|sapi|pipewire|alsa|xaudio/.test(low)) audio++;
      const m = line.match(/(?:bitters-present-gpu|SwapBuffers) #(\d+)/i);
      if (m) maxFrame = Math.max(maxFrame, Number(m[1]) || 0);
    }
    const health = !text.trim() ? 0 : errors > 0 ? 3 : stubs > 0 ? 2 : 1;
    return { lines: lines.length, errors, stubs, bitters, shochu, audio, engineMask: 0, maxFrame, health };
  }

  function wasmAnalyzeLog(text) {
    if (!text.trim()) {
      return { lines: 0, errors: 0, stubs: 0, bitters: 0, shochu: 0, audio: 0, engineMask: 0, maxFrame: 0, health: 0 };
    }
    if (!state.wasm) return jsAnalyzeLogFallback(text);

    const { exports, memory } = state.wasm;
    const len = writeUtf8ToWasm(text, exports.get_input_ptr(), exports.get_input_cap());
    exports.analyze_log(len);
    const res = new Uint32Array(memory.buffer, exports.get_result_ptr(), 9);
    return {
      lines: res[0],
      errors: res[1],
      stubs: res[2],
      bitters: res[3],
      shochu: res[4],
      audio: res[5],
      engineMask: res[6],
      maxFrame: res[7],
      health: res[8],
    };
  }

  async function initWasm() {
    try {
      const res = await fetch("/wasm/pisco_tracker.wasm");
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const bytes = await res.arrayBuffer();
      const { instance } = await WebAssembly.instantiate(bytes, {});
      state.wasm = {
        instance,
        exports: instance.exports,
        memory: instance.exports.memory,
        byteLength: bytes.byteLength,
      };
      runLogInspector();
      renderTable();
    } catch (_) {
      // JS fallback remains active.
    }
  }

  function updateKpis() {
    const games = state.games;
    const playable = games.filter((g) => statusClass(g.status) === "playable").length;
    const progress = games.filter((g) => statusClass(g.status) === "progress").length;
    els.kpiTracked.textContent = String(games.length);
    els.kpiPlayable.textContent = String(playable);
    els.kpiProgress.textContent = String(progress);
    els.kpiRoadmap.textContent = String(state.roadmap.length);
  }

  function renderStatusFilters() {
    const counts = { all: state.games.length };
    for (const g of state.games) {
      counts[g.status] = (counts[g.status] || 0) + 1;
    }

    const order = ["all", "Playable", "Works with Conditions", "In Progress", "Planned", "Broken", "Not Supported"];
    const buttons = order
      .filter((key) => key === "all" || counts[key])
      .map((key) => {
        const label = key === "all" ? `All (${counts.all})` : `${key} (${counts[key]})`;
        const active = state.statusFilter === key ? "is-active" : "";
        return `<button type="button" class="filter-btn ${active}" data-status="${escapeHtml(key)}">${escapeHtml(label)}</button>`;
      });

    els.statusFilters.innerHTML = buttons.join("");
    els.statusFilters.querySelectorAll("button").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.statusFilter = btn.dataset.status || "all";
        renderStatusFilters();
        renderTable();
      });
    });
  }

  function renderTable() {
    const query = state.searchQuery.trim();
    const api = state.apiFilter;
    const status = state.statusFilter;

    const scored = [];
    for (const game of state.games) {
      if (status !== "all" && game.status !== status) continue;
      if (api !== "all" && game.api !== api) continue;

      if (!query) {
        scored.push({ game, score: 1 });
        continue;
      }

      const hay = `${game.title} ${game.appid} ${game.engine} ${game.api} ${(game.executables || []).join(" ")} ${game.notes}`;
      const score = wasmScoreMatch(query, hay);
      if (score > 0) {
        scored.push({ game, score });
      }
    }

    if (query) {
      scored.sort((a, b) => b.score - a.score);
    }

    els.visibleCount.textContent = `(${scored.length})`;

    if (scored.length === 0) {
      els.gamesTbody.innerHTML = `<tr><td colspan="6" class="empty-state">No tracked titles match the active filters.</td></tr>`;
      return;
    }

    els.gamesTbody.innerHTML = scored
      .map(({ game }) => {
        const sc = statusClass(game.status);
        const exe = game.executables && game.executables.length ? game.executables.join(", ") : "Profile pending";
        const parity = game.tier3Parity
          ? `<span class="parity-tag synced">Tier 3</span>`
          : `<span class="parity-tag">Core</span>`;

        return `
          <tr data-appid="${escapeHtml(game.appid)}" tabindex="0">
            <td>
              <div class="title-cell">
                <span>${escapeHtml(game.title)}</span>
                <span class="exe-sub">${escapeHtml(exe)}</span>
              </div>
            </td>
            <td>
              <a class="appid-link" href="https://store.steampowered.com/app/${escapeHtml(game.appid)}" target="_blank" rel="noopener noreferrer">${escapeHtml(game.appid)}</a>
            </td>
            <td class="mono">${escapeHtml(game.engine)}</td>
            <td><span class="status-badge ${sc}">${escapeHtml(game.status)}</span></td>
            <td>${parity}</td>
            <td>${escapeHtml(game.notes)}</td>
          </tr>
        `;
      })
      .join("");

    els.gamesTbody.querySelectorAll("tr[data-appid]").forEach((row) => {
      row.addEventListener("click", (ev) => {
        if (ev.target && ev.target.closest("a")) return;
        const game = state.games.find((g) => g.appid === row.dataset.appid);
        if (game) openDrawer(game);
      });
      row.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") {
          ev.preventDefault();
          const game = state.games.find((g) => g.appid === row.dataset.appid);
          if (game) openDrawer(game);
        }
      });
    });
  }

  function renderChips(container, countEl, items) {
    countEl.textContent = `(${items.length})`;
    container.innerHTML = items
      .map(
        (item) => `
          <a class="chip-card" href="https://store.steampowered.com/app/${escapeHtml(item.appid)}" target="_blank" rel="noopener noreferrer">
            <span class="chip-title">${escapeHtml(item.title)}</span>
            <span class="chip-meta">AppID ${escapeHtml(item.appid)}${item.engine ? ` · ${escapeHtml(item.engine)}` : ""}</span>
          </a>
        `
      )
      .join("");
  }

  function renderStack() {
    els.stackGrid.innerHTML = state.stack
      .map((item) => {
        const meta = state.stackMeta[item.name];
        const pushed = meta && meta.pushedAt ? `pushed ${meta.pushedAt.slice(0, 10)}` : "FreeBSD x86_64";
        return `
          <a class="stack-card" href="${escapeHtml(item.url)}" target="_blank" rel="noopener noreferrer">
            <div class="stack-card-head">
              <strong>${escapeHtml(item.name)}</strong>
              <span class="stack-lang">${escapeHtml(item.lang)}</span>
            </div>
            <p class="stack-role">${escapeHtml(item.role)}</p>
            <span class="stack-sync">${escapeHtml(item.tier)} · ${escapeHtml(pushed)}</span>
          </a>
        `;
      })
      .join("");
  }

  function renderFlagBuilder() {
    els.flagsList.innerHTML = DATA.launchFlags
      .map((flag) => {
        const checked = state.activeFlags.has(flag.key) ? "checked" : "";
        const extraInput = flag.editable
          ? `<input type="text" class="flag-fps-input" id="fps-limit-input" value="${escapeHtml(state.fpsLimit)}" aria-label="FPS cap">`
          : "";
        return `
          <label class="flag-item">
            <input type="checkbox" data-flag="${escapeHtml(flag.key)}" ${checked}>
            <span>
              <span class="flag-key">${escapeHtml(flag.label)}</span>
              <span class="flag-desc">${escapeHtml(flag.desc)}</span>
              ${extraInput}
            </span>
          </label>
        `;
      })
      .join("");

    els.flagsList.querySelectorAll("input[type='checkbox']").forEach((cb) => {
      cb.addEventListener("change", () => {
        const key = cb.dataset.flag;
        if (cb.checked) state.activeFlags.add(key);
        else state.activeFlags.delete(key);
        updateLaunchOutputs();
      });
    });

    const fpsEl = document.getElementById("fps-limit-input");
    if (fpsEl) {
      fpsEl.addEventListener("click", (ev) => ev.stopPropagation());
      fpsEl.addEventListener("input", () => {
        state.fpsLimit = fpsEl.value.replace(/[^\d]/g, "") || "60";
        updateLaunchOutputs();
      });
    }

    updateLaunchOutputs();
  }

  function updateLaunchOutputs() {
    const envPairs = [];
    const jsonObj = {};
    for (const flag of DATA.launchFlags) {
      if (!state.activeFlags.has(flag.key)) continue;
      const val = flag.editable ? state.fpsLimit : flag.value;
      const quoted = /[:\s]/.test(val) ? `"${val}"` : val;
      envPairs.push(`${flag.key}=${quoted}`);
      jsonObj[flag.key] = val;
    }

    els.launchCmdOut.textContent = envPairs.length
      ? `${envPairs.join(" ")} %command%`
      : "%command%";
    els.launchJsonOut.textContent = JSON.stringify(jsonObj, null, 2);
  }

  function runLogInspector() {
    const text = els.logInput.value || "";
    const stats = wasmAnalyzeLog(text);

    const engines = [];
    if (stats.engineMask & (1 << 0)) engines.push("Unity");
    if (stats.engineMask & (1 << 1)) engines.push("Unreal");
    if (stats.engineMask & (1 << 2)) engines.push("LOVE2D");
    if (stats.engineMask & (1 << 3)) engines.push("D3D11");
    if (stats.engineMask & (1 << 4)) engines.push("D3D12");
    if (stats.engineMask & (1 << 5)) engines.push("OpenGL");
    if (stats.engineMask & (1 << 6)) engines.push("D3D9");

    const cards = [
      { label: "Lines", val: stats.lines },
      { label: "Errors", val: stats.errors },
      { label: "Stubs", val: stats.stubs },
      { label: "Bitters", val: stats.bitters },
      { label: "Shochu", val: stats.shochu },
      { label: "Max frame", val: stats.maxFrame },
    ];

    els.logMetrics.innerHTML = cards
      .map(
        (c) => `
          <div class="log-metric">
            <span>${escapeHtml(c.label)}</span>
            <strong>${escapeHtml(c.val)}</strong>
          </div>
        `
      )
      .join("");

    if (stats.health === 0) {
      els.logVerdict.textContent = "Paste a log or load a file to inspect it.";
    } else if (stats.health === 3) {
      els.logVerdict.textContent = `${stats.errors} error/SEH hit(s) across ${stats.lines} lines (${engines.join(", ") || "Unknown"}).`;
    } else if (stats.health === 2) {
      els.logVerdict.textContent = `${stats.stubs} unimplemented/fixme stub(s), ${stats.maxFrame} frame(s) presented (${engines.join(", ") || "Unknown"}).`;
    } else {
      els.logVerdict.textContent = `0 fatal errors, ${stats.maxFrame} frame(s) presented, ${stats.audio} audio hit(s) (${engines.join(", ") || "Unknown"}).`;
    }
  }

  function buildTierRows(game) {
    if (!game.profileSlug) {
      return `
        <div class="tier-row">
          <span>Tier 1 Core -> Tier 2 (${escapeHtml(game.engineSlug || "generic")})</span>
          <a href="https://github.com/buntatoes/pisco/blob/Pisco_Stable/docs/COMPATIBILITY_ARCHITECTURE.md" target="_blank" rel="noopener noreferrer">Architecture ↗</a>
        </div>
      `;
    }

    const slug = game.profileSlug;
    const links = [
      {
        label: `Pisco Launcher (Tier 3)`,
        href: `https://github.com/buntatoes/pisco/blob/Pisco_Stable/h/internal/gamefixes/games/${slug}.hln`,
        file: `${slug}.hln`,
      },
      {
        label: `Shochu NT/Win32 (Tier 3)`,
        href: `https://github.com/buntatoes/shochu/blob/Shochu_Stable/shochu/src/ntdll/games/${slug}.hln`,
        file: `${slug}.hln`,
      },
      {
        label: `Bitters GPU (Tier 3)`,
        href: `https://github.com/buntatoes/bitters/blob/stable/src/games/${slug}.zig`,
        file: `${slug}.zig`,
      },
      {
        label: `Tonic Speech (Tier 3)`,
        href: `https://github.com/buntatoes/tonic/blob/stable/src/tonic/games/${slug}.hln`,
        file: `${slug}.hln`,
      },
    ];

    return links
      .map(
        (l) => `
          <div class="tier-row">
            <span>${escapeHtml(l.label)}</span>
            <a href="${escapeHtml(l.href)}" target="_blank" rel="noopener noreferrer">${escapeHtml(l.file)} ↗</a>
          </div>
        `
      )
      .join("");
  }

  async function openDrawer(game) {
    els.drawerEyebrow.textContent = `AppID ${game.appid} · ${game.api}`;
    els.drawerTitle.textContent = game.title;
    els.drawerSteamLink.href = `https://store.steampowered.com/app/${game.appid}`;
    els.drawerSteamDbLink.href = `https://steamdb.info/app/${game.appid}/`;
    els.drawerIssueLink.href = `https://github.com/buntatoes/pisco/issues/new?title=${encodeURIComponent(`[Game] ${game.title} (${game.appid})`)}`;

    const sc = statusClass(game.status);
    els.drawerBody.innerHTML = `
      <div id="drawer-steam-slot" class="steam-card">
        <div class="steam-card-copy">Loading Steam metadata...</div>
      </div>

      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;">
        <span class="status-badge ${sc}">${escapeHtml(game.status)}</span>
        <span class="parity-tag">${escapeHtml(game.engine)}</span>
        ${game.tier3Parity ? '<span class="parity-tag synced">Tier 3 parity</span>' : ""}
      </div>

      <div class="code-box">
        <div class="code-box-head"><span>Notes</span></div>
        <pre>${escapeHtml(game.notes)}</pre>
      </div>

      <div class="code-box">
        <div class="code-box-head"><span>Regression gate</span></div>
        <pre>${escapeHtml(game.regressGate || "Tracked in SUPPORTED_GAMES.md")}</pre>
      </div>

      <div>
        <p class="drawer-section-label">Compatibility profile</p>
        <div class="tier-list">${buildTierRows(game)}</div>
      </div>

      <div class="code-box">
        <div class="code-box-head">
          <span>Debug launch command</span>
          <button type="button" class="btn small" id="drawer-copy-cmd">Copy</button>
        </div>
        <pre>PISCO_LOG=1 BITTERS_TRACE=1 %command%</pre>
      </div>
    `;

    const copyBtn = document.getElementById("drawer-copy-cmd");
    if (copyBtn) {
      copyBtn.addEventListener("click", () => {
        navigator.clipboard?.writeText("PISCO_LOG=1 BITTERS_TRACE=1 %command%");
        copyBtn.textContent = "Copied";
        setTimeout(() => (copyBtn.textContent = "Copy"), 1200);
      });
    }

    els.drawerBackdrop.hidden = false;
    els.drawer.hidden = false;

    try {
      const res = await fetch(`/api/steam/${encodeURIComponent(game.appid)}`);
      if (!res.ok) throw new Error("unavailable");
      const meta = await res.json();
      const slot = document.getElementById("drawer-steam-slot");
      if (!slot || !meta.found) return;
      const devs = (meta.developers || []).join(", ");
      slot.innerHTML = `
        ${meta.headerImage ? `<img src="${escapeHtml(meta.headerImage)}" alt="${escapeHtml(meta.name)} banner">` : ""}
        <div class="steam-card-copy">
          <strong>${escapeHtml(meta.name)}</strong>${devs ? ` · ${escapeHtml(devs)}` : ""}${meta.releaseDate ? ` · ${escapeHtml(meta.releaseDate)}` : ""}
          ${meta.shortDescription ? `<div style="margin-top:6px;">${escapeHtml(meta.shortDescription)}</div>` : ""}
        </div>
      `;
    } catch (_) {
      const slot = document.getElementById("drawer-steam-slot");
      if (slot) {
        slot.innerHTML = `<div class="steam-card-copy">Steam Store preview currently unavailable.</div>`;
      }
    }
  }

  function closeDrawer() {
    els.drawer.hidden = true;
    els.drawerBackdrop.hidden = true;
  }

  function mergeGames(liveGames) {
    const byId = new Map(DATA.games.map((g) => [g.appid, g]));
    return liveGames.map((g) => {
      const base = byId.get(g.appid) || {};
      return {
        ...base,
        ...g,
        executables: base.executables || [],
        profileSlug: base.profileSlug || "",
        tier3Parity: Boolean(base.tier3Parity),
        regressGate: base.regressGate || "Tracked in SUPPORTED_GAMES.md",
        engineSlug: base.engineSlug || "generic",
      };
    });
  }

  function parseMarkdownClientFallback(md) {
    const games = [];
    const roadmap = [];
    const lines = md.split(/\r?\n/);
    let inTable = false;
    let inRoadmap = false;
    for (const raw of lines) {
      const line = raw.trim();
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
        if (line.startsWith("| Game |") || line.startsWith("| :---")) continue;
        const cells = line
          .split("|")
          .slice(1, -1)
          .map((c) => c.replace(/\*\*/g, "").replace(/`/g, "").trim());
        if (cells.length >= 5 && /^\d+$/.test(cells[1])) {
          const eng = cells[2];
          const api = /D3D12/i.test(eng) ? "D3D12" : /D3D11/i.test(eng) ? "D3D11" : /D3D9/i.test(eng) ? "D3D9" : /OpenGL/i.test(eng) ? "OpenGL" : "Other";
          games.push({ title: cells[0], appid: cells[1], engine: eng, api, status: cells[3], notes: cells[4] });
        }
      }
      if (inRoadmap && line && !line.startsWith("#")) {
        const re = /`([^`]+)`\s*\(`(\d+)`\)/g;
        let m;
        while ((m = re.exec(line)) !== null) {
          roadmap.push({ title: m[1].trim(), appid: m[2].trim() });
        }
      }
    }
    return { games, roadmap };
  }

  async function syncFromEdge(forceRefresh) {
    els.edgeLabel.textContent = "Syncing...";
    const branch = state.branch;
    try {
      const url = `/api/tracker?branch=${encodeURIComponent(branch)}${forceRefresh ? "&refresh=1" : ""}`;
      const res = await fetch(url);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const ctype = res.headers.get("content-type") || "";
      if (!ctype.includes("application/json")) throw new Error("Non-JSON static preview");

      const data = await res.json();
      if (!data.ok || !Array.isArray(data.games) || data.games.length === 0) {
        throw new Error("Empty upstream tracker payload");
      }

      state.games = mergeGames(data.games);
      if (Array.isArray(data.roadmap) && data.roadmap.length) {
        const roadMapById = new Map(DATA.roadmap.map((r) => [r.appid, r]));
        state.roadmap = data.roadmap.map((r) => ({ ...(roadMapById.get(r.appid) || {}), ...r }));
      }
      if (Array.isArray(data.stack)) {
        const nextMeta = {};
        for (const item of data.stack) {
          if (item && item.ok) nextMeta[item.name] = item;
        }
        state.stackMeta = nextMeta;
      }

      els.edgeLabel.textContent = `Live (${branch})`;
      els.edgePill.classList.add("is-live");
    } catch (_) {
      try {
        const rawUrl = `https://raw.githubusercontent.com/buntatoes/pisco/${branch}/docs/SUPPORTED_GAMES.md`;
        const ghRes = await fetch(rawUrl);
        if (!ghRes.ok) throw new Error("GitHub raw failed");
        const parsed = parseMarkdownClientFallback(await ghRes.text());
        if (parsed.games.length > 0) {
          state.games = mergeGames(parsed.games);
          els.edgeLabel.textContent = `GitHub (${branch})`;
          els.edgePill.classList.add("is-live");
        }
      } catch (__) {
        els.edgeLabel.textContent = "Snapshot";
        els.edgePill.classList.remove("is-live");
      }
    }

    updateKpis();
    renderStatusFilters();
    renderTable();
    renderChips(els.roadmapGrid, els.roadmapCount, state.roadmap);
    renderStack();
  }

  function updateThemeButton() {
    const curr = document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark";
    els.themeToggle.textContent = curr === "dark" ? "Light" : "Dark";
  }

  function bindEvents() {
    updateThemeButton();
    els.themeToggle.addEventListener("click", () => {
      const curr = document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark";
      const next = curr === "dark" ? "light" : "dark";
      document.documentElement.setAttribute("data-theme", next);
      updateThemeButton();
      try {
        localStorage.setItem("pisco_theme", next);
      } catch (_) {}
    });

    els.gameSearch.addEventListener("input", () => {
      state.searchQuery = els.gameSearch.value;
      renderTable();
    });

    els.apiFilter.addEventListener("change", () => {
      state.apiFilter = els.apiFilter.value;
      renderTable();
    });

    els.branchSelect.addEventListener("change", () => {
      state.branch = els.branchSelect.value;
      syncFromEdge(false);
    });

    els.syncBtn.addEventListener("click", () => syncFromEdge(true));

    els.copyLaunchBtn.addEventListener("click", () => {
      navigator.clipboard?.writeText(els.launchCmdOut.textContent);
      els.copyLaunchBtn.textContent = "Copied";
      setTimeout(() => (els.copyLaunchBtn.textContent = "Copy"), 1200);
    });

    els.copyJsonBtn.addEventListener("click", () => {
      navigator.clipboard?.writeText(els.launchJsonOut.textContent);
      els.copyJsonBtn.textContent = "Copied";
      setTimeout(() => (els.copyJsonBtn.textContent = "Copy"), 1200);
    });

    document.querySelectorAll("button[data-sample]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const key = btn.dataset.sample;
        if (DATA.sampleLogs[key]) {
          els.logInput.value = DATA.sampleLogs[key];
          runLogInspector();
        }
      });
    });

    els.logInput.addEventListener("input", runLogInspector);

    els.logFileInput.addEventListener("change", async () => {
      const file = els.logFileInput.files && els.logFileInput.files[0];
      if (!file) return;
      els.logInput.value = await file.text();
      runLogInspector();
    });

    els.drawerClose.addEventListener("click", closeDrawer);
    els.drawerBackdrop.addEventListener("click", closeDrawer);
    window.addEventListener("keydown", (ev) => {
      if (ev.key === "Escape" && !els.drawer.hidden) closeDrawer();
    });
  }

  function init() {
    updateKpis();
    renderStatusFilters();
    renderTable();
    renderChips(els.roadmapGrid, els.roadmapCount, state.roadmap);
    renderChips(els.regressGrid, els.regressCount, DATA.regressCatalog);
    renderStack();
    renderFlagBuilder();
    runLogInspector();
    bindEvents();
    initWasm();
    syncFromEdge(false);
  }

  init();
})();
