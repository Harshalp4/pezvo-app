import { Injectable, signal } from '@angular/core';
import { HttpClient, HttpParams } from '@angular/common/http';
import { environment } from '../../environments/environment';
import { PermissionsService } from './permissions.service';

/** Just the fields the alert needs (mirrors a subset of Lead). */
interface LeadLite {
  id: string;
  name: string;
  phone: string;
  source: string | null;
  status: string;
  createdAt: string;
}

/**
 * Watches for new callback enquiries across the WHOLE admin — not just the
 * Leads page. It polls the New-leads endpoint on an interval and, whenever a
 * lead arrives that we haven't seen before, plays a chime, raises a global
 * toast and fires a browser notification (which reaches the operator even when
 * the admin tab is in the background). Started once from the shell.
 */
@Injectable({ providedIn: 'root' })
export class NewLeadNotifierService {
  private base = `${environment.apiBaseUrl}/api/admin/leads`;
  private timer: ReturnType<typeof setInterval> | null = null;
  private started = false;
  /** Epoch (ms) of the newest lead we've already accounted for. */
  private lastSeen = 0;
  private audioCtx: AudioContext | null = null;

  /** How often we check for new enquiries. */
  private static readonly POLL_MS = 20000;

  /** The latest incoming lead — drives the global toast (null = hidden). */
  readonly toast = signal<LeadLite | null>(null);
  /** Count of extra leads bundled with the current toast ("+2 more"). */
  readonly toastExtra = signal(0);
  /** Number of New enquiries — drives the sidebar badge. */
  readonly newCount = signal(0);

  constructor(private http: HttpClient, private perms: PermissionsService) {}

  start(): void {
    if (this.started) return;
    this.started = true;

    // Unlock audio on first interaction (browsers block it until a gesture).
    this.armAudio();
    // Ask once for permission to show OS notifications.
    if ('Notification' in window && Notification.permission === 'default') {
      Notification.requestPermission().catch(() => {});
    }

    // Baseline pass: learn what's already there WITHOUT alerting.
    this.poll(true);
    this.timer = setInterval(() => this.poll(false), NewLeadNotifierService.POLL_MS);
  }

  stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    this.started = false;
  }

  dismiss(): void {
    this.toast.set(null);
    this.toastExtra.set(0);
  }

  private poll(baseline: boolean): void {
    // Only staff who can see enquiries should be polling/alerting.
    if (!this.perms.has('customers.view')) return;

    const params = new HttpParams().set('status', 'New').set('pageSize', 50);
    this.http
      .get<{ data: { leads: LeadLite[]; total: number } }>(this.base, { params })
      .subscribe({
      next: (r) => {
        const rows = r.data?.leads ?? [];
        this.newCount.set(r.data?.total ?? rows.length);

        const newest = rows.reduce(
          (mx, l) => Math.max(mx, new Date(l.createdAt).getTime()),
          0
        );

        if (baseline) {
          this.lastSeen = newest;
          return;
        }

        const fresh = rows.filter(
          (l) => new Date(l.createdAt).getTime() > this.lastSeen
        );
        if (fresh.length === 0) return;

        this.lastSeen = newest;
        const latest = [...fresh].sort(
          (a, b) =>
            new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime()
        )[0];
        this.alert(latest, fresh.length);
      },
      error: () => {
        /* transient — try again next tick */
      },
    });
  }

  private alert(lead: LeadLite, count: number): void {
    this.toast.set(lead);
    this.toastExtra.set(count - 1);
    this.chime();

    if ('Notification' in window && Notification.permission === 'granted') {
      const title =
        count > 1 ? `${count} new callback requests` : 'New callback request';
      const n = new Notification(title, {
        body: `${lead.name} · ${lead.phone}`,
        tag: 'pezvo-new-lead',
        requireInteraction: false,
      });
      n.onclick = () => {
        window.focus();
        location.assign('/leads');
        n.close();
      };
    }

    // Auto-hide the in-app toast after a while (unless replaced by a newer one).
    const id = lead.id;
    setTimeout(() => {
      if (this.toast()?.id === id) this.dismiss();
    }, 14000);
  }

  // ── sound ──────────────────────────────────────────────────────────────────
  private armAudio(): void {
    const unlock = () => {
      try {
        this.audioCtx ??= new (window.AudioContext ||
          (window as unknown as { webkitAudioContext: typeof AudioContext })
            .webkitAudioContext)();
        this.audioCtx.resume().catch(() => {});
      } catch {
        /* no audio available */
      }
      window.removeEventListener('pointerdown', unlock);
    };
    window.addEventListener('pointerdown', unlock);
  }

  /** A short two-note "ding-dong" chime via WebAudio (no asset needed). */
  private chime(): void {
    try {
      const ctx =
        this.audioCtx ??
        new (window.AudioContext ||
          (window as unknown as { webkitAudioContext: typeof AudioContext })
            .webkitAudioContext)();
      this.audioCtx = ctx;
      const now = ctx.currentTime;
      const notes: Array<[number, number]> = [
        [880, 0],
        [1320, 0.16],
      ];
      for (const [freq, t] of notes) {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.value = freq;
        gain.gain.setValueAtTime(0.0001, now + t);
        gain.gain.exponentialRampToValueAtTime(0.3, now + t + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + t + 0.28);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now + t);
        osc.stop(now + t + 0.3);
      }
    } catch {
      /* ignore */
    }
  }
}
