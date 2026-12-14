#!/usr/bin/env -S dotnet fsi --nologo
// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026 buntatoes
//
// Dev-only crash and regression triage analyzer for PISCO_LOG, SHOCHU, BITTERS_TRACE,
// FreeBSD Linuxulator, and kernel/libc logs.
// Streams multi-million-line logs in O(1) memory, classifies fatal SEH/signal/glibc/kernel
// crashes, unresolved PE/ELF libraries, DXBC/SPIR-V/Vulkan/draw/GLX failures, and
// presentation progress, and prints pre-crash context.

open System
open System.Collections.Generic
open System.IO
open System.Text
open System.Text.RegularExpressions

type SehCrash = {
    LineNo: int64
    Signal: string
    FaultAddr: string
    Rip: string
    Ret0: string
    LastThunk: string
    Raw: string
}

type FrameProbe = {
    Frame: int
    MeanLuma: int
    NonBlackPct: int
    BrightPct: int
    Buckets: int
    FrameDraws: int
}

type LogEvent =
    | UnhandledSeh of SehCrash
    | HandledSeh of sigNum: string
    | FatalSignal of kind: string * raw: string
    | UnresolvedImport of symbol: string
    | UnresolvedSteamExport of symbol: string
    | MissingSharedLib of symbol: string
    | RuntimeWarning of detail: string
    | ShaderOk
    | ShaderFail of summary: string
    | VulkanError of summary: string
    | DrawFail of summary: string
    | DrawSkipped of kind: string
    | DispatchFail of summary: string
    | PresentGpu of frame: int
    | PresentSw of frame: int
    | FrameProbeEvent of FrameProbe
    | GlSwap of frame: int * width: int * height: int
    | StubWarning of summary: string
    | MetaField of key: string * value: string
    | PiscoNote of msg: string
    | Plain

module Patterns =
    let private mk (p: string) = Regex(p, RegexOptions.Compiled)

    let unhandledSeh =
        mk @"shochu-seh:\s+unhandled\s+sig=(\d+).*?fault=(0x[0-9a-fA-F]+)\s+rip=([^\s]+)\s+ret0=([^\s]+).*?last_thunk=([^\s]+)"

    let handledSeh = mk @"shochu-seh:\s+sig=(\d+)\s+#\d+"

    let fatalSignal =
        mk @"((?:malloc|free|realloc|calloc)\(\)|\*\*\*\s+(?:Segmentation fault|Bus error|Aborted|Illegal instruction|Floating point exception)|(?<=:\s)exited on signal \d+|\b(?:Segmentation fault|SIGSEGV|SIGABRT|SIGILL|SIGBUS|panic:|Unhandled exception|corrupted double-linked list|double free or corruption|corrupted size vs\. prev_size|Aborted)\b)"

    let unresolvedImport = mk @"shochu-ntdll:\s+unresolved\s+import\s+([^\s]+)"
    let unresolvedOrd = mk @"shochu-ntdll:\s+unresolved\s+ordinal\s+import\s+([^\s]+)"
    let unresolvedSteam = mk @"shochu-steam:\s+unresolved\s+steamclient64\s+export\s+""([^""]+)"""
    let missingSharedLib = mk @"error while loading shared libraries:\s+([^:]+):\s+cannot open shared object file"
    let symbolLookupErr = mk @"symbol lookup error:.*?undefined symbol:\s+([^\s,]+)"
    let preloadFail = mk @"ERROR:\s+ld\.so:\s+object\s+'([^']+)'\s+from LD_PRELOAD cannot be preloaded.*"
    let runtimeWarn = mk @"(X Error of failed request:.*|libGL error:.*|glXCreateContext.*failed|Connection failure:\s+Connection refused|ALSA lib .*?failed|unable to open slave)"
    let metaLine = mk @"^(Kernel|Distro|GPU|Mode|Linux Tuning|LD_LIBRARY_PATH|LD_PRELOAD):\s*(.+)$"

    let shaderOk = mk @"bitters-shader:\s+ok\b"
    let shaderFail = mk @"bitters-shader:\s+compileDxbcToSpirv\s+failed\s+\(([^)]+)\)\s+stage=([^\s]+)\s+kind=([^\s]+)(?:.*?op=(\d+))?"

    let bittersVk = mk @"bitters-vk:\s+([^\s]+)\s+failed\s+res=([^\s]+)(?:\s+(.*))?"
    let vkValidation = mk @"(VUID-[^\s:\]]+|VK_ERROR_[A-Z0-9_]+|Validation Error:\s*\[[^\]]+\])"

    let drawFail = mk @"bitters-draw:\s+recordDraw\s+#\d+\s+FAILED\s+err=([^\s]+)(?:\s+rt=([^\s]+)\s+fmt=([^\s]+))?"
    let drawSkip = mk @"bitters-draw:\s+skipped\s+#\d+\s+empty\s+(\w+)\s+spirv"
    let dispatchFail = mk @"bitters-cs:\s+(recordDispatch(?:Indirect)?)\s+#\d+\s+FAILED\s+err=([^\s]+)"

    let presentGpu = mk @"bitters-present-gpu\s+#(\d+):"
    let presentSw = mk @"bitters-present\s+#(\d+):"

    let frameProbe =
        mk @"bitters-frame-probe\s+#(\d+):.*?mean_luma=(\d+)\s+nonblack_pct=(\d+)\s+bright_pct=(\d+)\s+buckets=(\d+)\s+frame_draws=(\d+)"

    let glSwap =
        mk @"shochu-gl:\s+SwapBuffers\s+#(\d+)\s+hdc=0x[0-9a-fA-F]+\s+win=0x[0-9a-fA-F]+\s+\((\d+)x(\d+)\)"

    let stubWarn =
        mk @"\b(E_NOTIMPL|STATUS_NOT_IMPLEMENTED|DXGI_ERROR_DEVICE_REMOVED|DXGI_ERROR_DEVICE_HUNG|DXGI_ERROR_DEVICE_RESET)\b"

    let piscoPrefix = mk @"^Pisco:\s*(.+)$"

let (|Rx|_|) (re: Regex) (line: string) =
    let m = re.Match(line)
    if m.Success then
        Some [ for i in 1 .. m.Groups.Count - 1 -> m.Groups.[i].Value ]
    else
        None

let classifyLine (lineNo: int64) (line: string) : LogEvent =
    if String.IsNullOrWhiteSpace(line) then
        Plain
    else
        match line with
        | Rx Patterns.unhandledSeh [ sigNum; fault; rip; ret0; lastThunk ] ->
            UnhandledSeh {
                LineNo = lineNo
                Signal = sigNum
                FaultAddr = fault
                Rip = rip
                Ret0 = ret0
                LastThunk = lastThunk
                Raw = line
            }
        | Rx Patterns.handledSeh [ sigNum ] -> HandledSeh sigNum
        | Rx Patterns.unresolvedImport [ sym ] -> UnresolvedImport sym
        | Rx Patterns.unresolvedOrd [ sym ] -> UnresolvedImport sym
        | Rx Patterns.unresolvedSteam [ sym ] -> UnresolvedSteamExport sym
        | Rx Patterns.missingSharedLib [ libName ] -> MissingSharedLib libName
        | Rx Patterns.symbolLookupErr [ sym ] -> MissingSharedLib sym
        | Rx Patterns.preloadFail [ obj ] -> RuntimeWarning $"LD_PRELOAD cannot preload {obj}"
        | Rx Patterns.runtimeWarn [ detail ] -> RuntimeWarning detail
        | Rx Patterns.shaderOk _ -> ShaderOk
        | Rx Patterns.shaderFail [ err; stage; kind; op ] ->
            let opTag = if String.IsNullOrEmpty(op) then "" else $" op={op}"
            ShaderFail $"{stage}/{kind}: {err}{opTag}"
        | Rx Patterns.bittersVk [ fnName; res; _ ] -> VulkanError $"{fnName} res={res}"
        | Rx Patterns.drawFail [ err; rt; fmt ] ->
            if String.IsNullOrEmpty(rt) then DrawFail $"err={err}"
            else DrawFail $"err={err} rt={rt} fmt={fmt}"
        | Rx Patterns.drawSkip [ kind ] -> DrawSkipped kind
        | Rx Patterns.dispatchFail [ fnName; err ] -> DispatchFail $"{fnName} err={err}"
        | Rx Patterns.presentGpu [ n ] -> PresentGpu(int n)
        | Rx Patterns.presentSw [ n ] -> PresentSw(int n)
        | Rx Patterns.frameProbe [ frame; luma; nonBlack; bright; buckets; draws ] ->
            FrameProbeEvent {
                Frame = int frame
                MeanLuma = int luma
                NonBlackPct = int nonBlack
                BrightPct = int bright
                Buckets = int buckets
                FrameDraws = int draws
            }
        | Rx Patterns.glSwap [ n; w; h ] -> GlSwap(int n, int w, int h)
        | Rx Patterns.vkValidation [ tag ] -> VulkanError tag
        | Rx Patterns.fatalSignal [ kind ] -> FatalSignal(kind, line)
        | Rx Patterns.stubWarn [ code ] -> StubWarning code
        | Rx Patterns.metaLine [ k; v ] -> MetaField(k, v)
        | Rx Patterns.piscoPrefix [ msg ] -> PiscoNote msg
        | _ -> Plain

type RingBuffer<'T>(capacity: int) =
    let cap = max 0 capacity
    let buf = if cap > 0 then Array.zeroCreate<'T> cap else [||]
    let mutable count = 0
    let mutable head = 0

    member _.Add(item: 'T) =
        if cap > 0 then
            buf.[head] <- item
            head <- (head + 1) % cap
            if count < cap then count <- count + 1

    member _.Snapshot() : 'T list =
        if count = 0 then []
        else
            let start = if count < cap then 0 else head
            [ for i in 0 .. count - 1 -> buf.[(start + i) % cap] ]

let bump (dict: Dictionary<string, int>) (key: string) =
    match dict.TryGetValue(key) with
    | true, v -> dict.[key] <- v + 1
    | false, _ -> dict.[key] <- 1

type TriageReport = {
    TotalLines: int64
    HandledSehCount: int
    UnhandledCrashes: SehCrash list
    FatalSignals: (int64 * string * string) list
    UnresolvedImports: (string * int) list
    UnresolvedSteam: (string * int) list
    MissingSharedLibs: (string * int) list
    RuntimeWarnings: (string * int) list
    Kernel: string option
    Distro: string option
    Gpu: string option
    Mode: string option
    LinuxTuning: string option
    ShaderOkCount: int
    ShaderFailures: (string * int) list
    VulkanErrors: (string * int) list
    DrawFailures: (string * int) list
    DrawSkipped: (string * int) list
    DispatchFailures: (string * int) list
    StubWarnings: (string * int) list
    MaxPresentGpu: int
    MaxPresentSw: int
    MaxGlSwap: int
    LastGlSize: (int * int) option
    LastFrameProbe: FrameProbe option
    FirstFatalLine: int64 option
    PreCrashContext: (int64 * string) list
    TailContext: (int64 * string) list
    Verdict: string
}

let sortedCounts (dict: Dictionary<string, int>) =
    dict
    |> Seq.map (fun kv -> kv.Key, kv.Value)
    |> Seq.sortBy (fun (k, c) -> (-c, k))
    |> Seq.toList

let analyzeLines (contextSize: int) (lines: seq<string>) : TriageReport =
    let ring = RingBuffer<int64 * string>(contextSize)
    let mutable totalLines = 0L
    let mutable handledSeh = 0
    let unhandledCrashes = ResizeArray<SehCrash>()
    let fatalSignals = ResizeArray<int64 * string * string>()
    let unresolvedImports = Dictionary<string, int>(StringComparer.Ordinal)
    let unresolvedSteam = Dictionary<string, int>(StringComparer.Ordinal)
    let missingSharedLibs = Dictionary<string, int>(StringComparer.Ordinal)
    let runtimeWarnings = Dictionary<string, int>(StringComparer.Ordinal)
    let mutable kernel: string option = None
    let mutable distro: string option = None
    let mutable gpu: string option = None
    let mutable mode: string option = None
    let mutable linuxTuning: string option = None
    let mutable shaderOkCount = 0
    let shaderFailures = Dictionary<string, int>(StringComparer.Ordinal)
    let vulkanErrors = Dictionary<string, int>(StringComparer.Ordinal)
    let drawFailures = Dictionary<string, int>(StringComparer.Ordinal)
    let drawSkipped = Dictionary<string, int>(StringComparer.Ordinal)
    let dispatchFailures = Dictionary<string, int>(StringComparer.Ordinal)
    let stubWarnings = Dictionary<string, int>(StringComparer.Ordinal)
    let mutable maxPresentGpu = 0
    let mutable maxPresentSw = 0
    let mutable maxGlSwap = 0
    let mutable lastGlSize: (int * int) option = None
    let mutable lastProbe: FrameProbe option = None
    let mutable firstFatalLine: int64 option = None
    let mutable preCrashContext: (int64 * string) list = []

    let recordFatal (lineNo: int64) =
        if firstFatalLine.IsNone then
            firstFatalLine <- Some lineNo
            preCrashContext <- ring.Snapshot()

    for raw in lines do
        totalLines <- totalLines + 1L
        let line = raw.TrimEnd('\r')
        match classifyLine totalLines line with
        | UnhandledSeh crash ->
            recordFatal totalLines
            if unhandledCrashes.Count < 32 then unhandledCrashes.Add(crash)
        | HandledSeh _ ->
            handledSeh <- handledSeh + 1
        | FatalSignal(kind, msg) ->
            recordFatal totalLines
            if fatalSignals.Count < 32 then fatalSignals.Add(totalLines, kind, msg)
        | UnresolvedImport sym -> bump unresolvedImports sym
        | UnresolvedSteamExport sym -> bump unresolvedSteam sym
        | MissingSharedLib libName -> bump missingSharedLibs libName
        | RuntimeWarning detail -> bump runtimeWarnings detail
        | ShaderOk -> shaderOkCount <- shaderOkCount + 1
        | ShaderFail s -> bump shaderFailures s
        | VulkanError s -> bump vulkanErrors s
        | DrawFail s -> bump drawFailures s
        | DrawSkipped k -> bump drawSkipped k
        | DispatchFail s -> bump dispatchFailures s
        | PresentGpu n -> if n > maxPresentGpu then maxPresentGpu <- n
        | PresentSw n -> if n > maxPresentSw then maxPresentSw <- n
        | FrameProbeEvent fp -> lastProbe <- Some fp
        | GlSwap(n, w, h) ->
            if n > maxGlSwap then maxGlSwap <- n
            lastGlSize <- Some(w, h)
        | StubWarning code -> bump stubWarnings code
        | MetaField(k, v) ->
            match k with
            | "Kernel" -> if kernel.IsNone then kernel <- Some v
            | "Distro" -> if distro.IsNone then distro <- Some v
            | "GPU" -> if gpu.IsNone then gpu <- Some v
            | "Mode" -> if mode.IsNone then mode <- Some v
            | "Linux Tuning" -> if linuxTuning.IsNone then linuxTuning <- Some v
            | "LD_LIBRARY_PATH" ->
                if v.Contains("/fakeudev") then
                    bump runtimeWarnings "stale /fakeudev in LD_LIBRARY_PATH (Pisco pdev bypassed or leaked)"
                if v.Contains("/fakepulse") && (v.Contains("/pulseaudio") || v.Contains("linux/lib")) then
                    bump runtimeWarnings "stale /fakepulse in LD_LIBRARY_PATH alongside host PulseAudio libs"
            | "LD_PRELOAD" ->
                if v.Contains("gameoverlayrenderer.so") then
                    bump runtimeWarnings "Steam Overlay present in LD_PRELOAD (use PISCO_NO_OVERLAY=1 if unstable)"
            | _ -> ()
        | PiscoNote _
        | Plain -> ()

        ring.Add(totalLines, line)

    let hasCrash = unhandledCrashes.Count > 0 || fatalSignals.Count > 0
    let hasRenderErr =
        shaderFailures.Count > 0 || vulkanErrors.Count > 0 || drawFailures.Count > 0 || dispatchFailures.Count > 0
    let isBlackScreen =
        match lastProbe with
        | Some fp when fp.MeanLuma = 0 && fp.NonBlackPct = 0 -> true
        | _ -> false
    let hasMissing = unresolvedImports.Count > 0 || unresolvedSteam.Count > 0 || missingSharedLibs.Count > 0

    let verdict =
        if hasCrash then "CRASH"
        elif isBlackScreen then "BLACK_SCREEN"
        elif hasRenderErr then "RENDER_ERRORS"
        elif hasMissing then "MISSING_IMPORTS"
        else "HEALTHY"

    {
        TotalLines = totalLines
        HandledSehCount = handledSeh
        UnhandledCrashes = Seq.toList unhandledCrashes
        FatalSignals = Seq.toList fatalSignals
        UnresolvedImports = sortedCounts unresolvedImports
        UnresolvedSteam = sortedCounts unresolvedSteam
        MissingSharedLibs = sortedCounts missingSharedLibs
        RuntimeWarnings = sortedCounts runtimeWarnings
        Kernel = kernel
        Distro = distro
        Gpu = gpu
        Mode = mode
        LinuxTuning = linuxTuning
        ShaderOkCount = shaderOkCount
        ShaderFailures = sortedCounts shaderFailures
        VulkanErrors = sortedCounts vulkanErrors
        DrawFailures = sortedCounts drawFailures
        DrawSkipped = sortedCounts drawSkipped
        DispatchFailures = sortedCounts dispatchFailures
        StubWarnings = sortedCounts stubWarnings
        MaxPresentGpu = maxPresentGpu
        MaxPresentSw = maxPresentSw
        MaxGlSwap = maxGlSwap
        LastGlSize = lastGlSize
        LastFrameProbe = lastProbe
        FirstFatalLine = firstFatalLine
        PreCrashContext = preCrashContext
        TailContext = ring.Snapshot()
        Verdict = verdict
    }

let jsonEscape (s: string) =
    let sb = StringBuilder(s.Length + 8)
    for c in s do
        match c with
        | '"' -> sb.Append("\\\"") |> ignore
        | '\\' -> sb.Append("\\\\") |> ignore
        | '\n' -> sb.Append("\\n") |> ignore
        | '\r' -> sb.Append("\\r") |> ignore
        | '\t' -> sb.Append("\\t") |> ignore
        | c when int c < 0x20 -> sb.AppendFormat("\\u{0:x4}", int c) |> ignore
        | c -> sb.Append(c) |> ignore
    sb.ToString()

let printJson (topN: int) (r: TriageReport) =
    let kvArray (items: (string * int) list) =
        items
        |> List.truncate topN
        |> List.map (fun (k, c) -> sprintf "{\"key\":\"%s\",\"count\":%d}" (jsonEscape k) c)
        |> String.concat ","
        |> sprintf "[%s]"

    let crashArray =
        r.UnhandledCrashes
        |> List.map (fun c ->
            sprintf
                "{\"line\":%d,\"sig\":\"%s\",\"fault\":\"%s\",\"rip\":\"%s\",\"ret0\":\"%s\",\"last_thunk\":\"%s\"}"
                c.LineNo (jsonEscape c.Signal) (jsonEscape c.FaultAddr) (jsonEscape c.Rip) (jsonEscape c.Ret0) (jsonEscape c.LastThunk))
        |> String.concat ","
        |> sprintf "[%s]"

    printfn "{"
    printfn "  \"verdict\": \"%s\"," (jsonEscape r.Verdict)
    printfn "  \"total_lines\": %d," r.TotalLines
    printfn "  \"mode\": \"%s\"," (jsonEscape (Option.defaultValue "" r.Mode))
    printfn "  \"kernel\": \"%s\"," (jsonEscape (Option.defaultValue "" r.Kernel))
    printfn "  \"gpu\": \"%s\"," (jsonEscape (Option.defaultValue "" r.Gpu))
    printfn "  \"linux_tuning\": \"%s\"," (jsonEscape (Option.defaultValue "" r.LinuxTuning))
    printfn "  \"handled_seh\": %d," r.HandledSehCount
    printfn "  \"max_present_gpu\": %d," r.MaxPresentGpu
    printfn "  \"max_present_sw\": %d," r.MaxPresentSw
    printfn "  \"max_gl_swap\": %d," r.MaxGlSwap
    printfn "  \"shaders_ok\": %d," r.ShaderOkCount
    printfn "  \"unhandled_crashes\": %s," crashArray
    printfn "  \"unresolved_imports\": %s," (kvArray r.UnresolvedImports)
    printfn "  \"unresolved_steam\": %s," (kvArray r.UnresolvedSteam)
    printfn "  \"missing_shared_libs\": %s," (kvArray r.MissingSharedLibs)
    printfn "  \"runtime_warnings\": %s," (kvArray r.RuntimeWarnings)
    printfn "  \"shader_failures\": %s," (kvArray r.ShaderFailures)
    printfn "  \"vulkan_errors\": %s," (kvArray r.VulkanErrors)
    printfn "  \"draw_failures\": %s," (kvArray r.DrawFailures)
    printfn "  \"dispatch_failures\": %s," (kvArray r.DispatchFailures)
    printfn "  \"stub_warnings\": %s" (kvArray r.StubWarnings)
    printfn "}"

let printSection (title: string) (topN: int) (items: (string * int) list) =
    if not items.IsEmpty then
        let total = items |> List.sumBy snd
        printfn "\n%s (%d total, %d unique):" title total items.Length
        for (k, c) in items |> List.truncate topN do
            printfn "  %6dx  %s" c k
        if items.Length > topN then
            printfn "  ... (%d more omitted; raise --top to view)" (items.Length - topN)

let printHuman (sourceLabel: string) (topN: int) (r: TriageReport) =
    printfn "pisco-triage [%s]  source=%s" r.Verdict sourceLabel
    match r.Mode with Some m -> printfn "  Mode:           %s" m | None -> ()
    match r.Kernel with Some k -> printfn "  Kernel:         %s" k | None -> ()
    match r.Gpu with Some g -> printfn "  GPU:            %s" g | None -> ()
    match r.LinuxTuning with Some lt -> printfn "  Linux Tuning:   %s" lt | None -> ()
    printfn "  Lines scanned:  %d" r.TotalLines
    printfn "  Frames:         gpu_present=%d  sw_present=%d  gl_swaps=%d%s"
        r.MaxPresentGpu
        r.MaxPresentSw
        r.MaxGlSwap
        (match r.LastGlSize with Some(w, h) -> sprintf " (%dx%d)" w h | None -> "")
    printfn "  Shaders:        ok=%d  failed=%d  vk_errors=%d  draw_failed=%d  cs_failed=%d"
        r.ShaderOkCount
        (r.ShaderFailures |> List.sumBy snd)
        (r.VulkanErrors |> List.sumBy snd)
        (r.DrawFailures |> List.sumBy snd)
        (r.DispatchFailures |> List.sumBy snd)
    if r.HandledSehCount > 0 then
        printfn "  SEH (handled):  %d recovered VEH faults" r.HandledSehCount
    match r.LastFrameProbe with
    | Some fp ->
        printfn "  Last probe #%d:  mean_luma=%d  nonblack=%d%%  bright=%d%%  buckets=%d  draws=%d"
            fp.Frame fp.MeanLuma fp.NonBlackPct fp.BrightPct fp.Buckets fp.FrameDraws
    | None -> ()

    if not r.UnhandledCrashes.IsEmpty then
        printfn "\nUnhandled SEH Crashes (%d):" r.UnhandledCrashes.Length
        for c in r.UnhandledCrashes |> List.truncate topN do
            printfn "  L%-8d sig=%s fault=%s rip=%s ret0=%s last_thunk=%s"
                c.LineNo c.Signal c.FaultAddr c.Rip c.Ret0 c.LastThunk

    if not r.FatalSignals.IsEmpty then
        printfn "\nFatal Signals / Panics (%d):" r.FatalSignals.Length
        for (ln, kind, msg) in r.FatalSignals |> List.truncate topN do
            let clipped = if msg.Length > 140 then msg.Substring(0, 140) + "..." else msg
            printfn "  L%-8d [%s] %s" ln kind clipped

    printSection "Unresolved Win32/NT Imports" topN r.UnresolvedImports
    printSection "Unresolved Steam Exports" topN r.UnresolvedSteam
    printSection "Missing Linux Shared Libraries / Symbols" topN r.MissingSharedLibs
    printSection "Runtime / Linuxulator Warnings" topN r.RuntimeWarnings
    printSection "Shader Compilation Failures" topN r.ShaderFailures
    printSection "Vulkan / Pipeline Errors" topN r.VulkanErrors
    printSection "Draw Failures" topN r.DrawFailures
    printSection "Draw Skips (Empty SPIR-V)" topN r.DrawSkipped
    printSection "Compute Dispatch Failures" topN r.DispatchFailures
    printSection "Stub / HRESULT Warnings" topN r.StubWarnings

    let ctxLabel, ctxLines =
        match r.FirstFatalLine with
        | Some ln -> sprintf "Context Before First Fatal Event (L%d)" ln, r.PreCrashContext
        | None -> "Log Tail", r.TailContext

    if not ctxLines.IsEmpty then
        printfn "\n%s:" ctxLabel
        for (ln, text) in ctxLines do
            printfn "  %7d | %s" ln text

let runSelfTest () =
    let sample = [
        "Pisco: launching app 548430"
        "shochu-ntdll: unresolved import kernel32.dll!SetThreadDescription"
        "shochu-ntdll: unresolved import kernel32.dll!SetThreadDescription"
        "shochu-ntdll: unresolved ordinal import ole32.dll!#42"
        "shochu-steam: unresolved steamclient64 export \"SteamInternal_FindOrCreateUserInterface\""
        "bitters-shader: ok kind=vs len=1200 spv_words=412"
        "bitters-shader: ok kind=ps len=980 spv_words=310"
        "bitters-shader: compileDxbcToSpirv failed (UnsupportedOpcode) stage=ps kind=ps len=4096 op=148 optype=0 repr=0 nc=0"
        "bitters-vk: vkCreateGraphicsPipelines failed res=-13 vs_len=1200 ps_len=980"
        "bitters-draw: recordDraw #7 FAILED err=PipelineUnavailable rt=1920x1080 fmt=28 cnt=36 idx=1"
        "bitters-draw: skipped #8 empty ps spirv"
        "bitters-cs: recordDispatch #2 FAILED err=MissingShader grp=(8,8,1)"
        "bitters-present-gpu #14: ok"
        "bitters-frame-probe #14: mean_luma=42 nonblack_pct=88 bright_pct=12 buckets=95 frame_draws=120"
        "shochu-gl: SwapBuffers #3 hdc=0x100 win=0x200 (1920x1080)"
        "shochu-seh: sig=11 #1 fault=0x10 rip=0x140001000 rsp=0x7ff000"
        "shochu-seh: unhandled sig=11 code=1 err=0x4 veh=1 cr2=0x0 fault=0x0 rip=0x140123456(Game.exe+0x123456) ret0=0x140100000(Game.exe+0x100000) rsp=0x7fff00 rax=0x0 rcx=0x0 rdx=0x0 r8=0x0 last_thunk=D3D11CreateDevice"
    ]

    let r = analyzeLines 5 sample
    let assertEq name actual expected =
        if actual <> expected then
            failwithf "self-test failed (%s): got %A, expected %A" name actual expected

    assertEq "verdict" r.Verdict "CRASH"
    assertEq "total_lines" r.TotalLines (int64 sample.Length)
    assertEq "handled_seh" r.HandledSehCount 1
    assertEq "unhandled_count" r.UnhandledCrashes.Length 1
    assertEq "last_thunk" r.UnhandledCrashes.Head.LastThunk "D3D11CreateDevice"
    assertEq "unresolved_imports" r.UnresolvedImports [ ("kernel32.dll!SetThreadDescription", 2); ("ole32.dll!#42", 1) ]
    assertEq "unresolved_steam" r.UnresolvedSteam [ ("SteamInternal_FindOrCreateUserInterface", 1) ]
    assertEq "shaders_ok" r.ShaderOkCount 2
    assertEq "shader_fail" r.ShaderFailures [ ("ps/ps: UnsupportedOpcode op=148", 1) ]
    assertEq "vk_errors" r.VulkanErrors [ ("vkCreateGraphicsPipelines res=-13", 1) ]
    assertEq "draw_fail" r.DrawFailures [ ("err=PipelineUnavailable rt=1920x1080 fmt=28", 1) ]
    assertEq "draw_skip" r.DrawSkipped [ ("ps", 1) ]
    assertEq "dispatch_fail" r.DispatchFailures [ ("recordDispatch err=MissingShader", 1) ]
    assertEq "max_present_gpu" r.MaxPresentGpu 14
    assertEq "max_gl_swap" r.MaxGlSwap 3
    assertEq "last_gl_size" r.LastGlSize (Some(1920, 1080))
    assertEq "pre_crash_ctx_len" r.PreCrashContext.Length 5

    let blackLog = [ "bitters-frame-probe #10: mean_luma=0 nonblack_pct=0 bright_pct=0 buckets=1 frame_draws=0" ]
    assertEq "black_screen_verdict" (analyzeLines 5 blackLog).Verdict "BLACK_SCREEN"

    let healthyLog = [ "bitters-present-gpu #60: ok"; "bitters-frame-probe #60: mean_luma=55 nonblack_pct=90 bright_pct=20 buckets=80 frame_draws=50" ]
    assertEq "healthy_verdict" (analyzeLines 5 healthyLog).Verdict "HEALTHY"

    let freebsdLxCrashLog = [
        "Kernel: FreeBSD 15.1-RELEASE amd64"
        "GPU: amd (verified, pci 0x1002:0x744c, driver=unknown, bar=0 MiB, rebar=unknown)"
        "Mode: linux-target (linux_elf, bits=32, exec=/games/hl2_linux)"
        "Linux Tuning: stack_kib=2048 cpu_limit=8 AMD_DEBUG=useaco mesa_glthread=true"
        "LD_LIBRARY_PATH: /pisco/lib/linux/lib:/usr/local/steam-utils/lib32/fakeudev"
        "malloc(): unsorted double linked list corrupted"
        "pid 18917 (hl2_linux:sh9), jid 0, uid 1002: exited on signal 6"
    ]
    let rl = analyzeLines 5 freebsdLxCrashLog
    assertEq "freebsd_lx_verdict" rl.Verdict "CRASH"
    assertEq "freebsd_lx_fatal_count" rl.FatalSignals.Length 2
    assertEq "freebsd_lx_kind_0" (match rl.FatalSignals.[0] with (_, k, _) -> k) "malloc()"
    assertEq "freebsd_lx_kind_1" (match rl.FatalSignals.[1] with (_, k, _) -> k) "exited on signal 6"
    assertEq "freebsd_lx_mode" rl.Mode (Some "linux-target (linux_elf, bits=32, exec=/games/hl2_linux)")
    assertEq "freebsd_lx_tuning" rl.LinuxTuning (Some "stack_kib=2048 cpu_limit=8 AMD_DEBUG=useaco mesa_glthread=true")
    assertEq "freebsd_lx_fakeudev_warn" rl.RuntimeWarnings [ ("stale /fakeudev in LD_LIBRARY_PATH (Pisco pdev bypassed or leaked)", 1) ]

    let missingSoLog = [
        "readelf: error while loading shared libraries: libjson-c.so.5: cannot open shared object file: No such file or directory"
    ]
    let rm = analyzeLines 5 missingSoLog
    assertEq "missing_so_verdict" rm.Verdict "MISSING_IMPORTS"
    assertEq "missing_so_list" rm.MissingSharedLibs [ ("libjson-c.so.5", 1) ]

    printfn "pisco-triage self-test: PASS"

let printUsage () =
    eprintfn "Usage: dotnet fsi tools/pisco-triage.fsx -- [options] <logfile | ->"
    eprintfn "Options:"
    eprintfn "  --context <N>   Lines of context before first fatal event (default: 20)"
    eprintfn "  --top <N>       Max unique entries per failure category (default: 15)"
    eprintfn "  --json          Emit machine-readable JSON summary"
    eprintfn "  --self-test     Run built-in parser verification suite"
    eprintfn "  -h, --help      Show this help (pass after `--` under dotnet fsi)"

let readStdinLines () : seq<string> =
    seq {
        let mutable line = Console.ReadLine()
        while not (isNull line) do
            yield line
            line <- Console.ReadLine()
    }

let main (args: string[]) =
    let mutable contextN = 20
    let mutable topN = 15
    let mutable asJson = false
    let mutable selfTest = false
    let mutable showHelp = false
    let mutable inputPath: string option = None

    let mutable i = 0
    while i < args.Length do
        match args.[i] with
        | "--" -> ()
        | "-h" | "--help" -> showHelp <- true
        | "--json" -> asJson <- true
        | "--self-test" -> selfTest <- true
        | "--context" when i + 1 < args.Length ->
            i <- i + 1
            contextN <- max 0 (int args.[i])
        | "--top" when i + 1 < args.Length ->
            i <- i + 1
            topN <- max 1 (int args.[i])
        | a when a.StartsWith("--context=") ->
            contextN <- max 0 (int (a.Substring("--context=".Length)))
        | a when a.StartsWith("--top=") ->
            topN <- max 1 (int (a.Substring("--top=".Length)))
        | "-" -> inputPath <- Some "-"
        | a when a.StartsWith("-") ->
            eprintfn "Unknown option: %s" a
            printUsage ()
            exit 2
        | path -> inputPath <- Some path
        i <- i + 1

    if showHelp then
        printUsage ()
        exit 0

    if selfTest then
        runSelfTest ()
        exit 0

    match inputPath with
    | None ->
        printUsage ()
        exit 2
    | Some "-" ->
        let report = readStdinLines () |> analyzeLines contextN
        if asJson then printJson topN report else printHuman "<stdin>" topN report
    | Some path ->
        if not (File.Exists(path)) then
            eprintfn "pisco-triage: file not found: %s" path
            exit 1
        let report = File.ReadLines(path) |> analyzeLines contextN
        if asJson then printJson topN report else printHuman path topN report

let scriptArgs =
    fsi.CommandLineArgs
    |> Array.skip 1

main scriptArgs
