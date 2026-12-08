import { Component, inject, signal } from '@angular/core';
import { PwaService } from './pwa.service';
import { FacilityI18n } from '../features/facility/facility-i18n';

/** Bottom bar shown once a new build is downloaded. Never reloads by itself. */
@Component({
  selector: 'app-pwa-update-bar',
  standalone: true,
  template: `
    @if (pwa.updateReady() && !hidden()) {
      <div class="bar" role="status">
        <span>{{ i18n.t('updateReady') }}</span>
        <button class="go" (click)="pwa.reload()">{{ i18n.t('reloadNow') }}</button>
        <button class="later" (click)="hidden.set(true)">{{ i18n.t('later') }}</button>
      </div>
    }
  `,
  styles: [`
    .bar { position: fixed; left: 50%; bottom: 16px; transform: translateX(-50%); z-index: 1000;
      display: flex; gap: 12px; align-items: center; background: #044F60; color: #fff;
      padding: 10px 14px; border-radius: 12px; box-shadow: 0 6px 24px rgba(0,0,0,.2);
      font-size: 15px; max-width: calc(100vw - 32px); flex-wrap: wrap; }
    button { min-height: 40px; border-radius: 8px; padding: 0 14px; font: inherit; cursor: pointer; border: 0; }
    .go { background: #fff; color: #044F60; font-weight: 600; }
    .later { background: transparent; color: #fff; border: 1px solid rgba(255,255,255,.5); }
  `],
})
export class PwaUpdateBarComponent {
  pwa = inject(PwaService);
  i18n = inject(FacilityI18n);
  hidden = signal(false);
}
