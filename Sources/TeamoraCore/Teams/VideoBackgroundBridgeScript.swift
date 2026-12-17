import Foundation

/// Serialized payload pushed to/from the injected WebRTC virtual background hook.
public struct VideoBackgroundBridgePayload: Codable, Equatable, Sendable {
    public let version: Int
    public let mode: String
    public let blurIntensity: Double
    public let edgeSoftness: Double
    public let mirrorBackground: Bool
    public let grabWidth: Int
    public let grabHeight: Int

    public init(config: VideoBackgroundConfig, version: Int) {
        let dims = config.segmentationQuality.maskDimensions
        self.version = version
        self.mode = config.mode.rawValue
        self.blurIntensity = config.blurIntensity
        self.edgeSoftness = config.edgeSoftness
        self.mirrorBackground = config.mirrorBackgroundImage
        self.grabWidth = dims.width
        self.grabHeight = dims.height
    }

    public func toDictionary() -> [String: Any] {
        [
            "version": version,
            "mode": mode,
            "blurIntensity": blurIntensity,
            "edgeSoftness": edgeSoftness,
            "mirrorBackground": mirrorBackground,
            "grabWidth": grabWidth,
            "grabHeight": grabHeight
        ]
    }
}

/// Generates the CSP-safe JavaScript user script that intercepts `navigator.mediaDevices.getUserMedia`
/// to enable live, native Apple Vision-powered virtual backgrounds & background blur in Microsoft Teams calls.
public enum VideoBackgroundBridgeScript {
    public static let handlerName = "teamoraVideo"

    public static func makeUpdateConfigScript(config: VideoBackgroundConfig, version: Int) -> String {
        let payload = VideoBackgroundBridgePayload(config: config, version: version)
        let json = encodeJSON(payload)
        return "window.__teamoraSetVideoBackground && window.__teamoraSetVideoBackground(\(json));"
    }

    public static func makeBootstrapScript(initialConfig: VideoBackgroundConfig, version: Int) -> String {
        let payload = VideoBackgroundBridgePayload(config: initialConfig, version: version)
        let initialJSON = encodeJSON(payload)

        return """
        (function() {
          if (window.__teamoraVideoInstalled) return;
          window.__teamoraVideoInstalled = true;

          const HANDLER_NAME = '\(handlerName)';

          const postVideo = (payload) => {
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[HANDLER_NAME];
              if (handler && typeof handler.postMessage === 'function') {
                return Promise.resolve(handler.postMessage(payload));
              }
            } catch (_) {}
            return Promise.resolve(null);
          };

          const state = Object.assign({
            version: 0,
            mode: 'none',
            blurIntensity: 0.65,
            edgeSoftness: 0.45,
            mirrorBackground: false,
            grabWidth: 224,
            grabHeight: 126
          }, \(initialJSON));

          let bgCanvas = null;
          let bgLoadedVersion = -1;
          let bgLoadingVersion = -1;

          function decodeBase64ToBytes(b64) {
            const bin = atob(b64);
            const len = bin.length;
            const out = new Uint8Array(len);
            for (let i = 0; i < len; i++) {
              out[i] = bin.charCodeAt(i);
            }
            return out;
          }

          async function ensureBackgroundImageLoaded() {
            if (state.mode !== 'preset' && state.mode !== 'customImage') return;
            const targetVersion = state.version;
            if (bgLoadedVersion === targetVersion || bgLoadingVersion === targetVersion) return;
            bgLoadingVersion = targetVersion;

            try {
              const reply = await postVideo({ action: 'getBackgroundImage', version: targetVersion });
              if (!reply || !reply.jpeg || state.version !== targetVersion) {
                if (bgLoadingVersion === targetVersion) bgLoadingVersion = -1;
                return;
              }
              const bytes = decodeBase64ToBytes(reply.jpeg);
              let loaded = false;

              // Primary fast path: decode JPEG Blob via createImageBitmap (no DOM <img> URL load)
              if (typeof createImageBitmap === 'function') {
                try {
                  const blob = new Blob([bytes], { type: 'image/jpeg' });
                  const bitmap = await createImageBitmap(blob);
                  const c = document.createElement('canvas');
                  c.width = bitmap.width;
                  c.height = bitmap.height;
                  const ctx = c.getContext('2d');
                  ctx.drawImage(bitmap, 0, 0);
                  if (typeof bitmap.close === 'function') bitmap.close();
                  bgCanvas = c;
                  bgLoadedVersion = targetVersion;
                  loaded = true;
                } catch (_) {}
              }

              // 100% CSP-immune raw RGB pixel fallback via putImageData
              if (!loaded && state.version === targetVersion) {
                const rawReply = await postVideo({ action: 'getBackgroundPixels', version: targetVersion });
                if (rawReply && rawReply.rgb && rawReply.width && rawReply.height && state.version === targetVersion) {
                  const rgb = decodeBase64ToBytes(rawReply.rgb);
                  const w = rawReply.width;
                  const h = rawReply.height;
                  const c = document.createElement('canvas');
                  c.width = w;
                  c.height = h;
                  const ctx = c.getContext('2d');
                  const imgData = ctx.createImageData(w, h);
                  const dst = imgData.data;
                  const pxCount = w * h;
                  for (let i = 0, s = 0, d = 0; i < pxCount; i++, s += 3, d += 4) {
                    dst[d] = rgb[s];
                    dst[d + 1] = rgb[s + 1];
                    dst[d + 2] = rgb[s + 2];
                    dst[d + 3] = 255;
                  }
                  ctx.putImageData(imgData, 0, 0);
                  bgCanvas = c;
                  bgLoadedVersion = targetVersion;
                }
              }
            } catch (_) {
            } finally {
              if (bgLoadingVersion === targetVersion) bgLoadingVersion = -1;
            }
          }

          function applyConfig(cfg) {
            if (!cfg || typeof cfg !== 'object') return;
            const prevVersion = state.version;
            if (typeof cfg.version === 'number') state.version = cfg.version;
            if (typeof cfg.mode === 'string') state.mode = cfg.mode;
            if (typeof cfg.blurIntensity === 'number') state.blurIntensity = cfg.blurIntensity;
            if (typeof cfg.edgeSoftness === 'number') state.edgeSoftness = cfg.edgeSoftness;
            if (typeof cfg.mirrorBackground === 'boolean') state.mirrorBackground = cfg.mirrorBackground;
            if (typeof cfg.grabWidth === 'number' && cfg.grabWidth >= 64) state.grabWidth = cfg.grabWidth;
            if (typeof cfg.grabHeight === 'number' && cfg.grabHeight >= 36) state.grabHeight = cfg.grabHeight;

            if (state.mode === 'preset' || state.mode === 'customImage') {
              if (state.version !== prevVersion || bgLoadedVersion !== state.version) {
                ensureBackgroundImageLoaded();
              }
            }
          }

          window.__teamoraSetVideoBackground = applyConfig;

          // Pull latest config on document load (keeps pop-outs & nested iframes synchronized)
          postVideo({ action: 'syncConfig', version: state.version }).then((res) => {
            if (res && res.config) applyConfig(res.config);
          });

          // Fast 2-pass separable box blur on a compact offscreen canvas (works on every WebKit version)
          function blurImageDataInPlace(data, w, h, radius) {
            if (radius < 1) return;
            const tmp = new Uint8ClampedArray(data.length);
            const div = radius * 2 + 1;

            // Horizontal pass
            for (let y = 0; y < h; y++) {
              const rowOff = y * w * 4;
              let r = 0, g = 0, b = 0;
              for (let x = -radius; x <= radius; x++) {
                const cx = Math.min(w - 1, Math.max(0, x));
                const idx = rowOff + cx * 4;
                r += data[idx]; g += data[idx + 1]; b += data[idx + 2];
              }
              for (let x = 0; x < w; x++) {
                const outIdx = rowOff + x * 4;
                tmp[outIdx] = (r / div) | 0;
                tmp[outIdx + 1] = (g / div) | 0;
                tmp[outIdx + 2] = (b / div) | 0;
                tmp[outIdx + 3] = 255;

                const subX = Math.max(0, x - radius);
                const addX = Math.min(w - 1, x + radius + 1);
                const subIdx = rowOff + subX * 4;
                const addIdx = rowOff + addX * 4;
                r += data[addIdx] - data[subIdx];
                g += data[addIdx + 1] - data[subIdx + 1];
                b += data[addIdx + 2] - data[subIdx + 2];
              }
            }

            // Vertical pass
            for (let x = 0; x < w; x++) {
              let r = 0, g = 0, b = 0;
              for (let y = -radius; y <= radius; y++) {
                const cy = Math.min(h - 1, Math.max(0, y));
                const idx = (cy * w + x) * 4;
                r += tmp[idx]; g += tmp[idx + 1]; b += tmp[idx + 2];
              }
              for (let y = 0; y < h; y++) {
                const outIdx = (y * w + x) * 4;
                data[outIdx] = (r / div) | 0;
                data[outIdx + 1] = (g / div) | 0;
                data[outIdx + 2] = (b / div) | 0;
                data[outIdx + 3] = 255;

                const subY = Math.max(0, y - radius);
                const addY = Math.min(h - 1, y + radius + 1);
                const subIdx = (subY * w + x) * 4;
                const addIdx = (addY * w + x) * 4;
                r += tmp[addIdx] - tmp[subIdx];
                g += tmp[addIdx + 1] - tmp[subIdx + 1];
                b += tmp[addIdx + 2] - tmp[subIdx + 2];
              }
            }
          }

          function drawCover(ctx, source, dstW, dstH, mirror) {
            const srcW = source.width || source.videoWidth || dstW;
            const srcH = source.height || source.videoHeight || dstH;
            if (!srcW || !srcH) return;

            const scale = Math.max(dstW / srcW, dstH / srcH);
            const drawW = srcW * scale;
            const drawH = srcH * scale;
            const dx = (dstW - drawW) * 0.5;
            const dy = (dstH - drawH) * 0.5;

            ctx.save();
            ctx.imageSmoothingEnabled = true;
            ctx.imageSmoothingQuality = 'high';
            if (mirror) {
              ctx.translate(dstW, 0);
              ctx.scale(-1, 1);
            }
            ctx.drawImage(source, dx, dy, drawW, drawH);
            ctx.restore();
          }

          function isScreenShareConstraint(videoConstraint) {
            if (!videoConstraint || typeof videoConstraint !== 'object') return false;
            if (videoConstraint.mediaSource === 'screen' || videoConstraint.mediaSource === 'window') return true;
            if (videoConstraint.mandatory && videoConstraint.mandatory.chromeMediaSource) return true;
            return false;
          }

          function createVirtualBackgroundPipeline(rawStream) {
            const rawVideoTrack = rawStream.getVideoTracks()[0];
            if (!rawVideoTrack) return rawStream;

            const rawSettings = (typeof rawVideoTrack.getSettings === 'function' ? rawVideoTrack.getSettings() : {}) || {};
            const initialW = Math.min(1280, Math.max(320, rawSettings.width || 1280));
            const initialH = Math.min(720, Math.max(180, rawSettings.height || 720));

            const video = document.createElement('video');
            video.muted = true;
            video.playsInline = true;
            video.autoplay = true;
            video.srcObject = new MediaStream([rawVideoTrack]);
            video.play().catch(() => {});

            const outputCanvas = document.createElement('canvas');
            outputCanvas.width = initialW;
            outputCanvas.height = initialH;
            const outCtx = outputCanvas.getContext('2d', { alpha: false });

            const fgCanvas = document.createElement('canvas');
            fgCanvas.width = initialW;
            fgCanvas.height = initialH;
            const fgCtx = fgCanvas.getContext('2d');

            const grabCanvas = document.createElement('canvas');
            grabCanvas.width = state.grabWidth;
            grabCanvas.height = state.grabHeight;
            const grabCtx = grabCanvas.getContext('2d', { willReadFrequently: false });

            const maskCanvas = document.createElement('canvas');
            maskCanvas.width = state.grabWidth;
            maskCanvas.height = state.grabHeight;
            const maskCtx = maskCanvas.getContext('2d');
            let maskImageData = maskCtx.createImageData(maskCanvas.width, maskCanvas.height);

            const blurCanvas = document.createElement('canvas');
            blurCanvas.width = 96;
            blurCanvas.height = 54;
            const blurCtx = blurCanvas.getContext('2d', { willReadFrequently: true });

            // Prime first frame so captureStream immediately produces live frames
            outCtx.fillStyle = '#0f1118';
            outCtx.fillRect(0, 0, initialW, initialH);

            const captured = outputCanvas.captureStream(30);
            const outVideoTrack = captured.getVideoTracks()[0];

            let destroyed = false;
            let activeClones = 1;
            let hasMask = false;
            let maskInFlight = false;
            let lastConfigPoll = 0;

            function cleanup() {
              if (destroyed) return;
              destroyed = true;
              clearInterval(renderTimer);
              try { rawVideoTrack.stop(); } catch (_) {}
              try { video.pause(); video.srcObject = null; } catch (_) {}
            }

            rawVideoTrack.addEventListener('ended', () => {
              if (!destroyed) {
                destroyed = true;
                clearInterval(renderTimer);
                try { origOutStop.call(outVideoTrack); } catch (_) {}
              }
            });

            function requestSegmentationMask() {
              if (maskInFlight || destroyed || video.readyState < 2) return;
              maskInFlight = true;

              const gw = state.grabWidth;
              const gh = state.grabHeight;
              if (grabCanvas.width !== gw || grabCanvas.height !== gh) {
                grabCanvas.width = gw;
                grabCanvas.height = gh;
              }
              grabCtx.drawImage(video, 0, 0, gw, gh);
              let dataUrl = '';
              try {
                dataUrl = grabCanvas.toDataURL('image/jpeg', 0.65);
              } catch (_) {
                maskInFlight = false;
                return;
              }
              const comma = dataUrl.indexOf(',');
              const jpegBase64 = comma >= 0 ? dataUrl.slice(comma + 1) : dataUrl;

              postVideo({
                action: 'segment',
                jpeg: jpegBase64,
                version: state.version
              }).then((reply) => {
                if (!reply || destroyed) return;
                if (reply.config && reply.config.version !== state.version) {
                  applyConfig(reply.config);
                }
                if (reply.mask && reply.w && reply.h) {
                  const mw = reply.w;
                  const mh = reply.h;
                  if (maskCanvas.width !== mw || maskCanvas.height !== mh) {
                    maskCanvas.width = mw;
                    maskCanvas.height = mh;
                    maskImageData = maskCtx.createImageData(mw, mh);
                  }
                  const bytes = decodeBase64ToBytes(reply.mask);
                  const dst = maskImageData.data;
                  const count = Math.min(bytes.length, mw * mh);
                  for (let i = 0, d = 0; i < count; i++, d += 4) {
                    dst[d] = 255;
                    dst[d + 1] = 255;
                    dst[d + 2] = 255;
                    dst[d + 3] = bytes[i];
                  }
                  maskCtx.putImageData(maskImageData, 0, 0);
                  hasMask = true;
                }
              }).catch(() => {}).finally(() => {
                maskInFlight = false;
              });
            }

            function drawBlurredVideo(W, H, intensity) {
              // Scale down proportional to intensity, then apply fast 2-pass separable box blur
              const t = Math.min(1, Math.max(0.2, intensity));
              const bw = Math.max(40, Math.round(120 - t * 68));
              const bh = Math.max(24, Math.round(bw * (H / W)));
              if (blurCanvas.width !== bw || blurCanvas.height !== bh) {
                blurCanvas.width = bw;
                blurCanvas.height = bh;
              }
              blurCtx.imageSmoothingEnabled = true;
              blurCtx.drawImage(video, 0, 0, bw, bh);
              const imgData = blurCtx.getImageData(0, 0, bw, bh);
              const radius = Math.max(2, Math.round(2 + t * 4));
              blurImageDataInPlace(imgData.data, bw, bh, radius);
              blurImageDataInPlace(imgData.data, bw, bh, Math.max(1, radius - 1));
              blurCtx.putImageData(imgData, 0, 0);

              outCtx.imageSmoothingEnabled = true;
              outCtx.imageSmoothingQuality = 'high';
              outCtx.drawImage(blurCanvas, 0, 0, W, H);
            }

            function renderFrame() {
              if (destroyed) return;
              if (rawVideoTrack.readyState === 'ended') {
                cleanup();
                return;
              }

              // Keep config synced even inside nested iframes when idle in mode === 'none'
              const now = performance.now();
              if (now - lastConfigPoll > 550) {
                lastConfigPoll = now;
                postVideo({ action: 'syncConfig', version: state.version }).then((res) => {
                  if (res && res.config && res.config.version !== state.version) {
                    applyConfig(res.config);
                  }
                });
              }

              if (!outVideoTrack.enabled) return;
              if (video.readyState < 2 || !video.videoWidth || !video.videoHeight) return;

              // Fit output canvas to camera aspect ratio (capped at 1280x720 for smooth 30fps WebRTC)
              let W = video.videoWidth;
              let H = video.videoHeight;
              if (W > 1280) {
                const s = 1280 / W;
                W = 1280;
                H = Math.round(H * s);
              }
              if (outputCanvas.width !== W || outputCanvas.height !== H) {
                outputCanvas.width = W;
                outputCanvas.height = H;
                fgCanvas.width = W;
                fgCanvas.height = H;
              }

              if (state.mode === 'none') {
                outCtx.drawImage(video, 0, 0, W, H);
                return;
              }

              // Kick off next Apple Vision segmentation pass (backpressured to 1 in-flight)
              requestSegmentationMask();

              if ((state.mode === 'preset' || state.mode === 'customImage') && bgLoadedVersion !== state.version) {
                ensureBackgroundImageLoaded();
              }

              if (!hasMask) {
                // While the first Vision mask warms up (~15ms), show raw frame cleanly without flicker
                outCtx.drawImage(video, 0, 0, W, H);
                return;
              }

              // 1. Paint virtual background layer
              if (state.mode === 'blur') {
                drawBlurredVideo(W, H, state.blurIntensity);
              } else if (bgCanvas) {
                drawCover(outCtx, bgCanvas, W, H, state.mirrorBackground);
              } else {
                drawBlurredVideo(W, H, 0.55);
              }

              // 2. Cut out person foreground with hardware-bilinear smoothed alpha mask
              fgCtx.globalCompositeOperation = 'source-over';
              fgCtx.clearRect(0, 0, W, H);
              fgCtx.drawImage(video, 0, 0, W, H);
              fgCtx.globalCompositeOperation = 'destination-in';
              fgCtx.imageSmoothingEnabled = true;
              fgCtx.imageSmoothingQuality = 'high';
              fgCtx.drawImage(maskCanvas, 0, 0, W, H);
              fgCtx.globalCompositeOperation = 'source-over';

              // 3. Composite foreground cleanly onto background
              outCtx.drawImage(fgCanvas, 0, 0, W, H);
            }

            const renderTimer = setInterval(renderFrame, 33);

            // Preserve native camera track metadata & lifecycle semantics for Microsoft Teams
            const origOutStop = outVideoTrack.stop.bind(outVideoTrack);
            const origOutClone = outVideoTrack.clone.bind(outVideoTrack);

            function decorateTrack(track) {
              const origStop = track.stop.bind(track);
              try {
                Object.defineProperty(track, 'label', {
                  get: () => rawVideoTrack.label || 'Teamora Virtual Camera',
                  configurable: true
                });
              } catch (_) {}

              track.getSettings = function() {
                const base = (typeof rawVideoTrack.getSettings === 'function' ? rawVideoTrack.getSettings() : {}) || {};
                return Object.assign({}, base, {
                  width: outputCanvas.width,
                  height: outputCanvas.height,
                  frameRate: 30
                });
              };

              if (typeof rawVideoTrack.getCapabilities === 'function') {
                track.getCapabilities = function() {
                  return rawVideoTrack.getCapabilities();
                };
              }

              track.applyConstraints = function(c) {
                if (typeof rawVideoTrack.applyConstraints === 'function') {
                  return rawVideoTrack.applyConstraints(c);
                }
                return Promise.resolve();
              };

              let trackStopped = false;
              track.stop = function() {
                if (trackStopped) return;
                trackStopped = true;
                origStop();
                activeClones -= 1;
                if (activeClones <= 0) {
                  cleanup();
                }
              };

              track.clone = function() {
                activeClones += 1;
                const cloned = origOutClone();
                return decorateTrack(cloned);
              };

              return track;
            }

            decorateTrack(outVideoTrack);

            const outputStream = new MediaStream();
            outputStream.addTrack(outVideoTrack);
            rawStream.getAudioTracks().forEach((audioTrack) => outputStream.addTrack(audioTrack));
            return outputStream;
          }

          // Wrap navigator.mediaDevices.getUserMedia (leaving getDisplayMedia screen sharing untouched!)
          if (navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === 'function') {
            const originalGetUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
            navigator.mediaDevices.getUserMedia = async function(constraints) {
              if (!constraints || !constraints.video || isScreenShareConstraint(constraints.video)) {
                return originalGetUserMedia(constraints);
              }
              const rawStream = await originalGetUserMedia(constraints);
              try {
                return createVirtualBackgroundPipeline(rawStream);
              } catch (_) {
                return rawStream;
              }
            };
          }
        })();
        """
    }

    private static func encodeJSON<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
