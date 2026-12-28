import { TestBed, fakeAsync, flush } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { ActivatedRoute, convertToParamMap, provideRouter } from '@angular/router';
import { BehaviorSubject } from 'rxjs';
import { PermissionsService } from '../../core/permissions.service';
import { SettingsPageComponent } from './settings-page.component';
import { SettingsStore } from './settings-store.service';
import { CATEGORIES } from './settings-schema';

function setup(category: string | null, perms: string[] = ['*'], q: string | null = null) {
  const params = new BehaviorSubject(convertToParamMap(category ? { category } : {}));
  const query = new BehaviorSubject(convertToParamMap(q ? { q } : {}));
  const route = {
    paramMap: params, queryParamMap: query, fragment: new BehaviorSubject<string | null>(null),
    snapshot: { paramMap: params.value, queryParamMap: query.value },
  };
  TestBed.configureTestingModule({
    imports: [SettingsPageComponent],
    providers: [
      provideRouter([]), provideHttpClient(), provideHttpClientTesting(),
      { provide: ActivatedRoute, useValue: route },
      { provide: PermissionsService, useValue: { has: (k?: string | null) => !k || perms.includes('*') || k.split('|').some((x) => perms.includes(x)) } },
    ],
  });
  const fixture = TestBed.createComponent(SettingsPageComponent);
  fixture.detectChanges();
  const http = TestBed.inject(HttpTestingController);
  http.match((r) => r.url.endsWith('/api/admin/config')).forEach((r) => r.flush({ data: { wallet_max_rupees_per_order: '75', secret_anthropic_api_key: '••••ab12' } }));
  fixture.detectChanges();
  return { fixture, http, el: fixture.nativeElement as HTMLElement };
}

describe('SettingsPageComponent', () => {
  it('shows the 8 category tiles and Also here on the home page', () => {
    const { el } = setup(null);
    expect(el.querySelectorAll('.tile').length).toBe(8);
    expect(el.textContent).toContain('Rewards & wallet');
    expect(el.textContent).toContain('Also here');
  });

  for (const c of CATEGORIES) {
    it(`renders the ${c.name} page with every card`, () => {
      const { el } = setup(c.slug);
      expect(el.querySelector('h1')?.textContent).toContain(c.name);
      expect(el.querySelectorAll('section.sec[id]').length).toBe(c.sections.length);
      for (const id of c.sections) expect(el.querySelector(`[id="${id}"]`)).withContext(id).not.toBeNull();
    });
  }

  it('finds settings by current value and groups them by category', () => {
    const { el } = setup(null, ['*'], '75');
    expect(el.textContent).toContain('Pezvo Cash per order, at most');
    expect(el.textContent).toContain('Open in Rewards & wallet');
  });

  it('suggests related pages for “referral”', () => {
    const { el } = setup(null, ['*'], 'referral');
    expect(el.textContent).toContain('Referrals to check');
    expect(el.textContent).toContain('Marketing sources');
  });

  it('shows only the alarms card to alarms.settings users', () => {
    const { el } = setup(null, ['alarms.settings']);
    expect(el.querySelectorAll('.tile').length).toBe(1);
    TestBed.resetTestingModule();
    const ops = setup('ops', ['alarms.settings']);
    expect(ops.el.querySelectorAll('section.sec[id]').length).toBe(1);
    expect(ops.el.querySelector('#alarms')).not.toBeNull();
  });

  it('saves only the changed keys', fakeAsync(() => {
    const { fixture, http } = setup('rewards');
    const store = TestBed.inject(SettingsStore);
    store.set('cashback_percent', '2');
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('1 unsaved change');
    fixture.componentInstance.save();
    const req = http.expectOne((r) => r.method === 'PATCH');
    expect(req.request.body).toEqual({ cashback_percent: '2' });
    req.flush({ data: {} });
    flush();
    expect(store.dirtyCount()).toBe(0);
  }));
});
