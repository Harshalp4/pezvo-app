'use client';

import { useEffect } from 'react';

/** Registers the worker that makes the app installable. Skipped in development, where a
 *  cached build asset would just get in the way of the next edit. */
export function ServiceWorker() {
  useEffect(() => {
    if (process.env.NODE_ENV !== 'production') return;
    if (!('serviceWorker' in navigator)) return;

    const register = () => {
      navigator.serviceWorker.register('/sw.js').catch(() => {
        // An unregistered worker costs the install prompt, nothing else. Never block the app.
      });
    };

    if (document.readyState === 'complete') register();
    else window.addEventListener('load', register, { once: true });
  }, []);

  return null;
}
