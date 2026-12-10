import { Injectable, signal } from '@angular/core';

/** What the person picked. "system" follows the device's light/dark setting. */
export type ThemeChoice = 'dark' | 'light' | 'system';

const KEY = 'pezvo.admin.theme';

/**
 * Light / dark mode for the whole admin. Sets data-theme="dark" | "light" on
 * <html>; the colour tokens in styles.scss do the rest. index.html applies the
 * saved choice before Angular starts, so there is no flash on load.
 * Default (nothing saved): dark, the original look.
 */
@Injectable({ providedIn: 'root' })
export class ThemeService {
  readonly choice = signal<ThemeChoice>(this.read());
  private media: MediaQueryList | null = null;

  constructor() {
    try {
      this.media = window.matchMedia('(prefers-color-scheme: light)');
      this.media.addEventListener('change', () => {
        if (this.choice() === 'system') this.apply();
      });
    } catch {
      this.media = null;
    }
    this.apply();
  }

  set(choice: ThemeChoice): void {
    this.choice.set(choice);
    try {
      localStorage.setItem(KEY, choice);
    } catch {}
    this.apply();
  }

  /** The theme actually showing right now. */
  effective(): 'dark' | 'light' {
    const c = this.choice();
    if (c === 'system') return this.media?.matches ? 'light' : 'dark';
    return c;
  }

  private apply(): void {
    const t = this.effective();
    document.documentElement.setAttribute('data-theme', t);
    document
      .querySelector('meta[name="theme-color"]')
      ?.setAttribute('content', t === 'light' ? '#f3f7f8' : '#022a33');
  }

  private read(): ThemeChoice {
    try {
      const v = localStorage.getItem(KEY);
      return v === 'light' || v === 'system' || v === 'dark' ? v : 'dark';
    } catch {
      return 'dark';
    }
  }
}
