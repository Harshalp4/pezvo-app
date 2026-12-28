import { inject } from '@angular/core';
import { CanDeactivateFn } from '@angular/router';
import { SettingsStore } from './settings-store.service';

/** Leaving Settings with unsaved changes asks first (moving between categories keeps them). */
export const settingsLeaveGuard: CanDeactivateFn<unknown> = (_c, _r, _s, next) => {
  const store = inject(SettingsStore);
  const n = store.dirtyCount();
  if (n === 0 || (next?.url ?? '').startsWith('/settings')) return true;
  if (!confirm(`You have ${n} unsaved settings ${n === 1 ? 'change' : 'changes'}. Leave without saving?`)) return false;
  store.discard();
  return true;
};
