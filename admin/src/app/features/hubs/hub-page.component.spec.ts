import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { ActivatedRoute, provideRouter } from '@angular/router';
import { PermissionsService } from '../../core/permissions.service';
import { HubPageComponent } from './hub-page.component';

function setup(hub: string) {
  TestBed.configureTestingModule({
    imports: [HubPageComponent],
    providers: [
      provideRouter([]), provideHttpClient(), provideHttpClientTesting(),
      { provide: ActivatedRoute, useValue: { snapshot: { data: { hub } } } },
      { provide: PermissionsService, useValue: { has: () => true } },
    ],
  });
  const fixture = TestBed.createComponent(HubPageComponent);
  fixture.detectChanges();
  return { fixture, http: TestBed.inject(HttpTestingController), el: fixture.nativeElement as HTMLElement };
}

const reply = (http: HttpTestingController, part: string, data: unknown) =>
  http.match((r) => r.url.includes(part)).forEach((r) => r.flush({ success: true, data }));

describe('HubPageComponent', () => {
  it('customers hub shows live counts and what needs doing', () => {
    const { fixture, http, el } = setup('customers');
    reply(http, '/api/admin/customers', { items: [], totalCount: 42, page: 1, pageSize: 1, totalPages: 42 });
    reply(http, '/api/admin/leads', { leads: [], total: 3, page: 1, pageSize: 1 });
    reply(http, '/api/admin/referrals/count', { awaitingCheck: 2 });
    reply(http, '/api/admin/insights', { callBack: [] });
    fixture.detectChanges();
    expect(el.textContent).toContain('42 customers');
    expect(el.textContent).toContain('3 new');
    expect(el.textContent).toContain('2 waiting');
    expect(el.textContent).toContain('3 enquiries to call back');
    expect(el.textContent).toContain('2 referrals to check');
  });

  it('shows no number when a count fails to load', () => {
    const { fixture, http, el } = setup('catalog');
    http.match(() => true).forEach((r) => { if (!r.cancelled) r.flush('x', { status: 500, statusText: 'err' }); });
    fixture.detectChanges();
    expect(el.querySelectorAll('.count').length).toBe(0);
    expect(el.textContent).toContain('Services & items');
  });

  it('marketing hub flags a missing first channel and open-ended banners', () => {
    const { fixture, http, el } = setup('marketing');
    reply(http, '/marketing/channels', []);
    reply(http, '/api/admin/coupons', []);
    reply(http, 'gift-cards', []);
    reply(http, '/api/admin/banners', [{ status: 'live', endDate: null }]);
    reply(http, 'offer-ribbons', []);
    http.match(() => true).forEach((r) => r.flush({ data: [] }));
    fixture.detectChanges();
    expect(el.textContent).toContain('1 live');
    expect(el.textContent).toContain('Create your first channel');
    expect(el.textContent).toContain('1 banner live with no end date');
  });
});
