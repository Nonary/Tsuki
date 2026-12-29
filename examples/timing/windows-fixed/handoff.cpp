// On-device fixture, not a playback path. Uses the installed pacing plugin for
// the scheduled Composition control, and the same recorded producer for all
// arms.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include "pacing_provider.h"
#include <Presentation.h>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <d3d11_1.h>
#include <dcomp.h>
#include <dxgi1_6.h>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>
#include <windows.h>
#include <wrl/client.h>
using Microsoft::WRL::ComPtr;
using U = uint64_t;
static U freq;
static U us(U q) { return q / freq * 1000000 + (q % freq) * 1000000 / freq; }
static U now() {
  LARGE_INTEGER x;
  QueryPerformanceCounter(&x);
  return us(x.QuadPart);
}
static void ck(HRESULT hr, const char *where) {
  if (FAILED(hr)) {
    fprintf(stderr, "%s: %08lx\n", where, hr);
    throw std::runtime_error(where);
  }
}
#define OK(x) ck((x), #x)
static void need(bool v, const char *why) {
  if (!v)
    throw std::runtime_error(why);
}
static bool same(LUID a, LUID b) {
  return a.LowPart == b.LowPart && a.HighPart == b.HighPart;
}
struct OpenDC {
  HDC dc;
  UINT handle;
  LUID luid;
  UINT source;
};
struct Scan {
  UINT handle, source;
  BOOLEAN blank;
  UINT line;
};
struct Frame {
  U offset, rtp, due = 0, sub = 0, flip = 0, notice = 0, target = 0, ref = 0,
                 id = 0;
  int warm = 0, priorOutstanding = 0, immediate = 0, postBlank = -1;
};
struct Test {
  bool comp = false, capped = false, guard = false, aim = false,
       physical = false;
  HWND hwnd{};
  MONITORINFOEXW mi{};
  OpenDC dc{};
  LONG(WINAPI *scan)(Scan *) {};
  double period = 0, blankUs = 0;
  ComPtr<ID3D11Device> dev;
  ComPtr<ID3D11DeviceContext1> ctx;
  ComPtr<IDXGIFactory2> factory;
  ComPtr<IDCompositionDevice> dcomp;
  ComPtr<IDCompositionTarget> root;
  ComPtr<IDCompositionVisual> visual;
  ComPtr<IPresentationManager> pm;
  ComPtr<IPresentationSurface> surface;
  ComPtr<IDXGISwapChain1> swap;
  ComPtr<IPresentationBuffer> buf[5];
  ComPtr<ID3D11RenderTargetView> view[5];
  ComPtr<ID3D11Query> done;
  HANDLE surfaceHandle{}, admission{};
  const StreamingPacingV1 *api{};
  Policy *policy{};
  std::vector<Frame> frames;
  std::vector<int> map{-1};
  U seen = 0, lastFlip = 0, latest = 0;
  unsigned noBuffer = 0, overwritten = 0, blankChecks = 0, edges = 0,
           gpuReady = 0, composed = 0, independent = 0;
  unsigned rasterErrors = 0, blankSamples = 0, minLine = ~0u, maxLine = 0;
  LONG rasterError = 0;
  unsigned idleRestarts = 0;
  int local = -1;
  UINT width = 0, height = 0;
  bool token = false;
  int phase = 0;
  void init(const std::wstring &mode, const wchar_t *dll) {
    comp = mode == L"stock" || mode == L"one";
    capped = mode == L"one";
    aim = mode == L"aim";
    guard = mode == L"blank" || aim;
    need(comp || guard || mode == L"sync", "unknown arm");
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    WNDCLASSW wc{};
    wc.lpfnWndProc = DefWindowProcW;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"StreamingFixedHandoffFixture";
    RegisterClassW(&wc);
    auto mon = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
    mi.cbSize = sizeof(mi);
    need(GetMonitorInfoW(mon, &mi), "monitor");
    auto rc = mi.rcMonitor;
    width = rc.right - rc.left;
    height = rc.bottom - rc.top;
    hwnd = CreateWindowExW(
        WS_EX_TOPMOST | (comp ? WS_EX_NOREDIRECTIONBITMAP : 0),
        wc.lpszClassName, L"Moonlight fixed-refresh pacing test (Esc to stop)",
        WS_POPUP, rc.left, rc.top, width, height, nullptr, nullptr,
        wc.hInstance, nullptr);
    need(hwnd != nullptr, "window");
    ShowWindow(hwnd, SW_SHOW);
    ShowWindow(hwnd, SW_RESTORE);
    SetForegroundWindow(hwnd);
    UpdateWindow(hwnd);
    ComPtr<ID3D11DeviceContext> ctx0;
    OK(D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
        D3D11_CREATE_DEVICE_BGRA_SUPPORT |
            D3D11_CREATE_DEVICE_PREVENT_INTERNAL_THREADING_OPTIMIZATIONS,
        nullptr, 0, D3D11_SDK_VERSION, &dev, nullptr, &ctx0));
    OK(ctx0.As(&ctx));
    ComPtr<IDXGIDevice> dx;
    OK(dev.As(&dx));
    ComPtr<IDXGIAdapter> adapter;
    OK(dx->GetAdapter(&adapter));
    OK(adapter->GetParent(IID_PPV_ARGS(&factory)));
    auto g = GetModuleHandleW(L"gdi32.dll");
    auto open =
        (LONG(WINAPI *)(OpenDC *))GetProcAddress(g, "D3DKMTOpenAdapterFromHdc");
    scan = (LONG(WINAPI *)(Scan *))GetProcAddress(g, "D3DKMTGetScanLine");
    dc.dc = CreateDCW(mi.szDevice, mi.szDevice, nullptr, nullptr);
    need(dc.dc && open && !open(&dc), "open physical output");
    DeleteDC(dc.dc);
    DXGI_ADAPTER_DESC ad{};
    OK(adapter->GetDesc(&ad));
    need(same(ad.AdapterLuid, dc.luid), "wrong rendering adapter");
    UINT n = 0, m = 0;
    need(!GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &n, &m),
         "display paths");
    std::vector<DISPLAYCONFIG_PATH_INFO> paths(n);
    std::vector<DISPLAYCONFIG_MODE_INFO> modes(m);
    need(!QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &n, paths.data(), &m,
                             modes.data(), nullptr),
         "display config");
    unsigned matched = 0;
    for (UINT i = 0; i < n; ++i) {
      auto &q = paths[i];
      if (!same(q.sourceInfo.adapterId, dc.luid) ||
          q.sourceInfo.id != dc.source)
        continue;
      need(q.targetInfo.targetAvailable && q.targetInfo.modeInfoIdx < m &&
               modes[q.targetInfo.modeInfoIdx].infoType ==
                   DISPLAYCONFIG_MODE_INFO_TYPE_TARGET,
           "unqualified display");
      auto &sig =
          modes[q.targetInfo.modeInfoIdx].targetMode.targetVideoSignalInfo;
      need(sig.vSyncFreq.Numerator && sig.vSyncFreq.Denominator &&
               sig.totalSize.cy >= sig.activeSize.cy &&
               sig.activeSize.cy == height,
           "unknown physical timing");
      period = 1e6 * sig.vSyncFreq.Denominator / sig.vSyncFreq.Numerator;
      blankUs = period * (sig.totalSize.cy - height) / sig.totalSize.cy;
      ++matched;
    }
    need(matched == 1 && period > 8100 && period < 8500,
         "need one matched 120 Hz output");
    auto disable = (HRESULT(WINAPI *)())GetProcAddress(
        GetModuleHandleW(L"dxgi.dll"), "DXGIDisableVBlankVirtualization");
    physical = disable && disable() == S_OK && scan;
    fprintf(
        stderr,
        "%ux%u period %.2fus mode-derived blank %.2fus physical raster %d\n",
        width, height, period, blankUs, physical);
    if (comp) {
      ComPtr<IPresentationFactory> pf;
      OK(CreatePresentationFactory(dev.Get(), IID_PPV_ARGS(&pf)));
      need(pf->IsPresentationSupportedWithIndependentFlip(),
           "no independent flip support");
      OK(pf->CreatePresentationManager(&pm));
      OK(pm->EnablePresentStatisticsKind(
          PresentStatisticsKind_IndependentFlipFrame, true));
      OK(pm->EnablePresentStatisticsKind(PresentStatisticsKind_CompositionFrame,
                                         true));
      OK(pm->ForceVSyncInterrupt(true));
      OK(DCompositionCreateSurfaceHandle(COMPOSITIONOBJECT_READ |
                                             COMPOSITIONOBJECT_WRITE,
                                         nullptr, &surfaceHandle));
      OK(pm->CreatePresentationSurface(surfaceHandle, &surface));
      surface->SetTag(1);
      RECT src{0, 0, LONG(width), LONG(height)};
      OK(surface->SetSourceRect(&src));
      OK(surface->SetAlphaMode(DXGI_ALPHA_MODE_IGNORE));
      OK(surface->SetColorSpace(DXGI_COLOR_SPACE_RGB_FULL_G22_NONE_P709));
      OK(DCompositionCreateDevice(dx.Get(), IID_PPV_ARGS(&dcomp)));
      OK(dcomp->CreateTargetForHwnd(hwnd, TRUE, &root));
      OK(dcomp->CreateVisual(&visual));
      ComPtr<IUnknown> content;
      OK(dcomp->CreateSurfaceFromHandle(surfaceHandle, &content));
      OK(visual->SetContent(content.Get()));
      OK(root->SetRoot(visual.Get()));
      OK(dcomp->Commit());
      for (int i = 0; i < 5; i++) {
        D3D11_TEXTURE2D_DESC td{};
        td.Width = width;
        td.Height = height;
        td.MipLevels = td.ArraySize = td.SampleDesc.Count = 1;
        td.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        td.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
        td.MiscFlags = D3D11_RESOURCE_MISC_SHARED_NTHANDLE |
                       D3D11_RESOURCE_MISC_SHARED |
                       D3D11_RESOURCE_MISC_SHARED_DISPLAYABLE;
        ComPtr<ID3D11Texture2D> tex;
        OK(dev->CreateTexture2D(&td, nullptr, &tex));
        OK(dev->CreateRenderTargetView(tex.Get(), nullptr, &view[i]));
        OK(pm->AddBufferFromResource(tex.Get(), &buf[i]));
      }
      auto lib = LoadLibraryExW(dll, nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
      auto get = lib ? (StreamingGetPacingV1)GetProcAddress(lib, "streaming_get_pacing_v1")
                     : nullptr;
      api = get ? get() : nullptr;
      need(streaming_pacing_compatible(api), "pacing plugin");
      int32_t fixed[6]{};
      policy = api->open(120, 120, 0, 1, 1,
                         STREAMING_FIXED_PACING | 2 /* historical 1.4.2 recovery bit */, fixed);
      need(policy != nullptr, "open pacer");
    } else {
      ComPtr<IDXGIFactory5> f5;
      BOOL tearing = FALSE;
      OK(factory.As(&f5));
      OK(f5->CheckFeatureSupport(DXGI_FEATURE_PRESENT_ALLOW_TEARING, &tearing,
                                 sizeof(tearing)));
      need(tearing, "no DXGI tearing support");
      DXGI_SWAP_CHAIN_DESC1 d{};
      d.Width = width;
      d.Height = height;
      d.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
      d.SampleDesc.Count = 1;
      d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
      d.BufferCount = 5;
      d.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
      d.AlphaMode = DXGI_ALPHA_MODE_IGNORE;
      d.Flags = DXGI_SWAP_CHAIN_FLAG_FRAME_LATENCY_WAITABLE_OBJECT |
                DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING;
      OK(factory->CreateSwapChainForHwnd(dev.Get(), hwnd, &d, nullptr, nullptr,
                                         &swap));
      OK(factory->MakeWindowAssociation(hwnd, DXGI_MWA_NO_WINDOW_CHANGES));
      ComPtr<IDXGISwapChain2> sw2;
      OK(swap.As(&sw2));
      OK(sw2->SetMaximumFrameLatency(1));
      admission = sw2->GetFrameLatencyWaitableObject();
      need(admission != nullptr, "no waitable admission");
      ComPtr<ID3D11Texture2D> tex;
      OK(swap->GetBuffer(0, IID_PPV_ARGS(&tex)));
      OK(dev->CreateRenderTargetView(tex.Get(), nullptr, &view[0]));
      D3D11_QUERY_DESC q{D3D11_QUERY_EVENT, 0};
      OK(dev->CreateQuery(&q, &done));
    }
  }
  void feedback(U id, U time, U ref) {
    if (!id || id >= map.size() || id <= seen || map[id] < 0)
      return;
    U n = now();
    if (time > n || n - time > 100000 || time <= lastFlip)
      return;
    auto &f = frames[map[id]];
    f.flip = time;
    f.notice = n;
    f.ref = ref;
    seen = id;
    lastFlip = time;
    if (comp)
      api->displayed(policy, map[id] + 1, time, n);
  }
  void poll() {
    if (comp) {
      for (int i = 0; i < 64; ++i) {
        ComPtr<IPresentStatistics> s;
        if (pm->GetNextPresentStatistics(&s) != S_OK || !s)
          break;
        if (s->GetKind() == PresentStatisticsKind_CompositionFrame)
          ++composed;
        ComPtr<IIndependentFlipFramePresentStatistics> f;
        if (SUCCEEDED(s.As(&f)))
          ++independent;
        if (f && f->GetContentTag() == 1 &&
            same(f->GetOutputAdapterLUID(), dc.luid) &&
            f->GetOutputVidPnSourceId() == dc.source)
          feedback(f->GetPresentId(), f->GetDisplayedTime().value / 10, 0);
      }
    } else {
      DXGI_FRAME_STATISTICS st{};
      if (swap->GetFrameStatistics(&st) == S_OK &&
          st.SyncQPCTime.QuadPart > 0) {
        int delta = int(st.PresentRefreshCount - st.SyncRefreshCount);
        if (abs(delta) <= 4)
          feedback(st.PresentCount,
                   U(us(st.SyncQPCTime.QuadPart) + delta * period),
                   st.PresentRefreshCount);
      }
    }
  }
  void pump() {
    MSG m;
    while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
      if (m.message == WM_QUIT || m.message == WM_CLOSE ||
          m.message == WM_DISPLAYCHANGE)
        throw std::runtime_error("window closed");
      TranslateMessage(&m);
      DispatchMessageW(&m);
    }
    need(IsWindowVisible(hwnd) && !(GetAsyncKeyState(VK_ESCAPE) & 0x8000),
         "user stopped test");
  }
  bool testBlank() { // Never authorize an active scanline. Require an observed
                     // edge, not merely a stale true bit.
    if (!physical || blankUs < 100 || seen != latest || !lastFlip ||
        now() - lastFlip > 25000 || GetForegroundWindow() != hwnd)
      return false;
    ++blankChecks;
    bool ready = false;
    U start = now(), active = 0;
    Scan r{dc.handle, dc.source};
    do {
      if (!ready && ctx->GetData(done.Get(), nullptr, 0,
                                 D3D11_ASYNC_GETDATA_DONOTFLUSH) == S_OK) {
        ready = true;
        ++gpuReady;
      }
      U before = now();
      if (LONG err = scan(&r)) {
        ++rasterErrors;
        rasterError = err;
        return false;
      }
      U n = now();
      if (!r.blank) {
        minLine = std::min(minLine, r.line);
        maxLine = std::max(maxLine, r.line);
        if (!aim && r.line + height / 16 < height)
          return false;
        active = before;
      } else if (!active) {
        ++blankSamples;
        return false;
      } else {
        ++blankSamples;
        ++edges;
        return ready && n - active < std::min(100., blankUs / 4) &&
               n - before < 50;
      }
      if (aim && !r.blank && r.line + height / 8 < height)
        SwitchToThread();
    } while (now() - start < (aim ? period + 450 : 450));
    return false;
  }
  bool handoff(int ix, bool warm) {
    auto &f = frames[ix];
    int b = 0;
    if (comp) {
      if (!warm && capped && latest != seen)
        return false;
      for (; b < 5; ++b) {
        boolean ok = false;
        OK(buf[b]->IsAvailable(&ok));
        if (ok)
          break;
      }
      if (b == 5) {
        ++noBuffer;
        return false;
      }
    } else if (!token) {
      auto wake = WaitForSingleObject(admission, 0);
      if (wake == WAIT_TIMEOUT)
        return false;
      need(wake == WAIT_OBJECT_0, "admission lost");
      token = true;
    }
    U prep = now();
    int latched = 1;
    U target = 0;
    const bool idle =
        comp && capped && !warm && lastFlip && prep - lastFlip >= 100000;
    if (idle) {
      need(latest == seen, "cannot restart with an unconfirmed present");
      api->reset(policy);
    }
    if (comp) {
      StreamingFrameMeta meta{};
      meta.tags[0] = ix + 1;
      meta.tags[1] = UINT(f.rtp);
      meta.tags[2] = 1;
      target = api->plan(policy, &meta, f.due, prep, &latched);
    }
    const float bg[] = {.075f, .09f, .12f, 1}, fg[] = {.85f, .85f, .85f, 1};
    ctx->ClearRenderTargetView(view[b].Get(), bg);
    D3D11_RECT bars[16];
    int k = 0;
    for (int x = (ix * 8) % 320 - 32; x < (int)width && k < 16; x += 320)
      bars[k++] = {std::max(x, 0), 0, std::min(x + 32, int(width)),
                   LONG(height)};
    ctx->ClearView(view[b].Get(), fg, bars, k);
    if (!comp)
      ctx->End(done.Get());
    ctx->Flush();
    U ready = now();
    U id = 0;
    if (comp) {
      api->prepared(policy, prep, ready);
      if (idle) {
        // No outstanding OS present. Re-seed with a synchronized ASAP picture;
        // the ordinary one-pending gate still requires its own display event.
        target = 0;
        ++idleRestarts;
      } else if (capped && !warm) {
        need(lastFlip && ready - lastFlip < 100000,
             "stale independent feedback");
        U next = lastFlip + U(period);
        while (next < ready + 1000)
          next += U(period + .5);
        target = next - U(period / 3);
      }
      f.target = target;
      SystemInterruptTime t{target * 10};
      OK(pm->SetTargetTime(t));
      OK(surface->SetBuffer(buf[b].Get()));
      id = pm->GetNextPresentId();
      f.sub = now();
      OK(pm->Present());
      api->commit(policy, ix + 1, f.sub, 1, 0, target ? target : f.sub);
    } else {
      f.immediate = guard && !warm && testBlank();
      f.sub = now();
      OK(swap->Present(f.immediate ? 0 : 1,
                       f.immediate ? DXGI_PRESENT_ALLOW_TEARING : 0));
      token = false;
      if (f.immediate) {
        Scan r{dc.handle, dc.source};
        if (!scan(&r))
          f.postBlank = r.blank;
      }
      UINT n;
      OK(swap->GetLastPresentCount(&n));
      id = n;
    }
    f.priorOutstanding = int(latest - seen);
    latest = id;
    f.id = id;
    if (map.size() <= id)
      map.resize(id + 1, -1);
    map[id] = ix;
    return true;
  }
  void run(const wchar_t *input, const wchar_t *out) {
    std::ifstream in(input);
    U off, rtp;
    for (int i = 0; i < 120; i++)
      frames.push_back({U(i * period), U(i * 750), 0, 0, 0, 0, 0, 0, 0, 1});
    U prev = 0;
    while (in >> off >> rtp) {
      need(off >= prev && off < 30000000, "bad offsets");
      frames.push_back({off, 90000 + rtp});
      prev = off;
    }
    need(frames.size() > 360, "too few input frames");
    U base = now() + 25000, stop = 0;
    size_t i = 0;
    bool started = false;
    for (;;) {
      pump();
      poll();
      U n = now();
      if (i == 120 && !started) {
        if (local >= 0) {
          if (handoff(local, true))
            local = -1;
          continue;
        }
        if (!lastFlip || seen != latest) {
          if (n >= base + 2000000) {
            fprintf(stderr,
                    "warmup latest %llu seen %llu raw independent %u composed "
                    "%u iconic %d foreground %d last %llu\n",
                    latest, seen, independent, composed, IsIconic(hwnd),
                    GetForegroundWindow() == hwnd, lastFlip);
            throw std::runtime_error("no matched warmup feedback");
          }
          SwitchToThread();
          continue;
        }
        base = lastFlip + U(period * 4) + phase;
        started = true;
      }
      while (i < frames.size() && (i < 120 || started) &&
             n >= base + frames[i].offset) {
        if (local >= 0)
          ++overwritten;
        frames[i].due = base + frames[i].offset;
        local = int(i++);
      }
      if (local >= 0 && handoff(local, frames[local].warm != 0))
        local = -1;
      if (i == frames.size()) {
        if (!stop)
          stop = n + 125000;
        if (n > stop)
          break;
      }
      if (started && capped && latest != seen)
        need(n < frames[map[latest]].sub + 100000,
             "lost independent flip; stopped rather than queuing");
      SwitchToThread();
    }
    std::ofstream log(out);
    need(bool(log), "cannot write output");
    log << "frame,warm,due,submit,target,present,display,notice,refresh,prior_"
           "unconfirmed,immediate,post_blank\n";
    int j = 0;
    for (auto &f : frames)
      log << ++j << ',' << f.warm << ',' << f.due << ',' << f.sub << ','
          << f.target << ',' << f.id << ',' << f.flip << ',' << f.notice << ','
          << f.ref << ',' << f.priorOutstanding << ',' << f.immediate << ','
          << f.postBlank << '\n';
    need(bool(log), "output failed");
    fprintf(stderr,
            "overwritten %u, no-buffer attempts %u, qualified for raster check "
            "%u, GPU ready %u, observed blank edges %u\n",
            overwritten, noBuffer, blankChecks, gpuReady, edges);
    if (capped)
      fprintf(stderr, "confirmed-idle synchronized restarts %u\n",
              idleRestarts);
    if (guard)
      fprintf(stderr,
              "raster errors %u (last %08lx), active line range %u..%u, blank "
              "samples %u\n",
              rasterErrors, rasterError, minLine, maxLine, blankSamples);
    if (comp)
      api->close(policy);
  }
};
int wmain(int argc, wchar_t **argv) {
  try {
    need(argc == 6,
         "usage: handoff stock|one|sync|blank|aim offsets.tsv out.csv "
         "core.vrr.dll phase_us");
    LARGE_INTEGER f;
    QueryPerformanceFrequency(&f);
    freq = f.QuadPart;
    Test test;
    test.phase = _wtoi(argv[5]);
    need(test.phase >= 0 && test.phase < 8300, "invalid phase");
    std::wstring mode = argv[1];
    test.init(mode, argv[4]);
    test.run(argv[2], argv[3]);
    return 0;
  } catch (const std::exception &e) {
    fprintf(stderr, "fixture stopped: %s\n", e.what());
    return 1;
  }
}
