'use client';

import {
  useCallback,
  useEffect,
  useRef,
  type CSSProperties,
} from 'react';

export type ArchifyEmbedProps = {
  /** Public URL path, e.g. `/archify/gateway-routing.html` */
  src: string;
  title: string;
  height?: number;
  caption?: string;
  className?: string;
  /**
   * `viewer` (default) — full Archify chrome (toolbar, Present Stage, exports).
   * `surface` — Archify `?embed=1` gallery mode (diagram only; no Present).
   */
  mode?: 'viewer' | 'surface';
};

type ArchifyWindow = Window & {
  Archify?: { presentation?: { exit?: () => void } };
};

type FullscreenDocument = Document & {
  webkitExitFullscreen?: () => Promise<void> | void;
};

type FullscreenElement = HTMLElement & {
  webkitRequestFullscreen?: () => Promise<void> | void;
};

function withArchifyMode(src: string, mode: 'viewer' | 'surface'): string {
  const url = new URL(src, 'http://local.invalid');
  url.searchParams.delete('embed');
  url.searchParams.delete('present');
  if (mode === 'surface') url.searchParams.set('embed', '1');
  return `${url.pathname}${url.search}${url.hash}`;
}

/**
 * Promote Archify Presentation Stage to real browser fullscreen.
 * Archify Present fills 100dvh of its window only — inside an iframe that is
 * the iframe box unless the iframe document enters Fullscreen.
 * Same-origin: hook the native Present button click (keeps user activation).
 */
function bindPresentFullscreen(iframe: HTMLIFrameElement): () => void {
  const win = iframe.contentWindow as ArchifyWindow | null;
  const doc = iframe.contentDocument as FullscreenDocument | null;
  if (!win || !doc) return () => {};

  const html = doc.documentElement as FullscreenElement;
  const btn = doc.getElementById('btn-present');
  if (!btn) return () => {};

  const enterFs = () => {
    const req = html.requestFullscreen?.bind(html) ?? html.webkitRequestFullscreen?.bind(html);
    if (req) void Promise.resolve(req()).catch(() => {});
  };

  const exitFs = () => {
    if (!doc.fullscreenElement && !document.fullscreenElement) return;
    const exit =
      doc.exitFullscreen?.bind(doc) ??
      document.exitFullscreen?.bind(document) ??
      doc.webkitExitFullscreen?.bind(doc);
    if (exit) void Promise.resolve(exit()).catch(() => {});
  };

  const onPresentClick = () => {
    // Archify's own listener runs first (registered at init); attribute is set.
    if (html.getAttribute('data-present') === 'true') enterFs();
    else exitFs();
  };

  const onFullscreenChange = () => {
    const fs = doc.fullscreenElement ?? document.fullscreenElement;
    if (!fs && html.getAttribute('data-present') === 'true') {
      try {
        win.Archify?.presentation?.exit?.();
      } catch {
        html.removeAttribute('data-present');
      }
    }
  };

  btn.addEventListener('click', onPresentClick);
  doc.addEventListener('fullscreenchange', onFullscreenChange);
  document.addEventListener('fullscreenchange', onFullscreenChange);

  return () => {
    btn.removeEventListener('click', onPresentClick);
    doc.removeEventListener('fullscreenchange', onFullscreenChange);
    document.removeEventListener('fullscreenchange', onFullscreenChange);
  };
}

/**
 * Embeds a finalized Archify HTML diagram.
 * Prefer `mode="viewer"` so Archify toolbar + Presentation Stage work;
 * host promotes Present to browser fullscreen (see bindPresentFullscreen).
 */
export function ArchifyEmbed({
  src,
  title,
  height = 720,
  caption,
  className,
  mode = 'viewer',
}: ArchifyEmbedProps) {
  const iframeRef = useRef<HTMLIFrameElement>(null);
  const unbindRef = useRef<(() => void) | null>(null);
  const iframeSrc = withArchifyMode(src, mode);

  const onLoad = useCallback(() => {
    unbindRef.current?.();
    unbindRef.current = null;
    const iframe = iframeRef.current;
    if (!iframe || mode !== 'viewer') return;
    unbindRef.current = bindPresentFullscreen(iframe);
  }, [mode]);

  useEffect(
    () => () => {
      unbindRef.current?.();
      unbindRef.current = null;
    },
    [],
  );

  const style = {
    '--pd-embed-h': `${height}px`,
  } as CSSProperties;

  return (
    <figure className={className} style={style}>
      <div className="pd-archify-frame">
        <iframe
          ref={iframeRef}
          src={iframeSrc}
          title={title}
          loading="lazy"
          allow="fullscreen"
          onLoad={onLoad}
          style={{ height: 'var(--pd-embed-h)', minHeight: 320 }}
        />
      </div>
      {caption ? <figcaption className="pd-archify-caption">{caption}</figcaption> : null}
    </figure>
  );
}
