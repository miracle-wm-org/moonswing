// What the landing page shows of Moonswing itself: screenshots and the demo
// video under public/media/, all shot by tool/website_media/capture.sh, each in
// a `-dark` and a `-light` take — Moonswing's Glassy and Forest themes — so
// the page can follow the site's own theme.

/** A file under public/media/, as the browser asks for it (under `base`). */
export function media(path: string): string {
  const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');
  return `${base}media/${path}`;
}

/** A file under public/, under `base`. */
export function asset(path: string): string {
  const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');
  return `${base}${path}`;
}

/**
 * mulberry32: a small seeded generator, so anything "random" on the page
 * (the stars) is the same on every build.
 */
export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
