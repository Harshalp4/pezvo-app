import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { map } from 'rxjs';
import { PermissionsService } from './permissions.service';

/**
 * Route guard that enforces a permission key from the route's `data.perm`.
 * Ensures permissions are loaded first, then blocks (redirects to a page the
 * user CAN see) if they lack the key. Complements the API-side enforcement so a
 * hidden page can't be reached by typing its URL.
 */
export const permissionGuard: CanActivateFn = (route) => {
  const perms = inject(PermissionsService);
  const router = inject(Router);
  const required = route.data?.['perm'] as string | undefined;

  return perms.ensureLoaded().pipe(
    map(() => {
      if (perms.has(required)) return true;
      // Send them somewhere they’re allowed. Dashboard first, else Orders/login.
      if (perms.has('dashboard.view')) return router.parseUrl('/dashboard');
      if (perms.has('orders.view')) return router.parseUrl('/orders');
      return router.parseUrl('/login');
    })
  );
};
