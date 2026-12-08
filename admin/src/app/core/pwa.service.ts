import { Injectable, NgZone, inject, signal } from '@angular/core';
import { SwUpdate } from '@angular/service-worker';
import { filter } from 'rxjs';

interface InstallPromptEvent extends Event {
  prompt(): Promise<void>;
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>;
}

/**
 * Installable app (PWA) helpers.
 * - updateReady: a new build was downloaded; the user reloads when convenient,
 *   so nobody loses a half-done intake mid-scan.
 * - canInstall: Chrome/Edge/Android offered an install prompt.
 * - iosHint: iPad/iPhone Safari has no prompt; show "Share → Add to Home Screen".
 */
@Injectable({ providedIn: 'root' })
export class PwaService {
  private sw = inject(SwUpdate);
  private deferred: InstallPromptEvent | null = null;

  readonly updateReady = signal(false);
  readonly canInstall = signal(false);
  readonly installed = signal(isStandalone());
  readonly iosHint = signal(isIos() && !isStandalone());

  constructor() {
    if (this.sw.isEnabled) {
      this.sw.versionUpdates
        .pipe(filter(e => e.type === 'VERSION_READY'))
        .subscribe(() => this.updateReady.set(true));
      this.sw.unrecoverable.subscribe(() => location.reload());
      // Long-open shop screens: check for a new build every 30 minutes.
      // Outside Angular's zone so the app still counts as idle (the service
      // worker registers once the app is stable).
      inject(NgZone).runOutsideAngular(() =>
        setInterval(() => this.sw.checkForUpdate().catch(() => {}), 30 * 60 * 1000));
    }
    if (typeof window !== 'undefined') {
      window.addEventListener('beforeinstallprompt', e => {
        e.preventDefault();
        this.deferred = e as InstallPromptEvent;
        this.canInstall.set(true);
      });
      window.addEventListener('appinstalled', () => {
        this.deferred = null;
        this.canInstall.set(false);
        this.installed.set(true);
      });
    }
  }

  async install() {
    if (!this.deferred) return;
    await this.deferred.prompt();
    await this.deferred.userChoice.catch(() => null);
    this.deferred = null;
    this.canInstall.set(false);
  }

  reload() {
    this.sw.activateUpdate().finally(() => location.reload());
  }
}

function isStandalone() {
  if (typeof window === 'undefined') return false;
  return window.matchMedia?.('(display-mode: standalone)').matches || (navigator as any).standalone === true;
}

function isIos() {
  if (typeof navigator === 'undefined') return false;
  const ua = navigator.userAgent;
  // iPadOS 13+ reports as Mac; detect touch.
  return /iPad|iPhone|iPod/.test(ua) || (ua.includes('Macintosh') && navigator.maxTouchPoints > 1);
}
