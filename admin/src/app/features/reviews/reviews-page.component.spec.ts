import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { PermissionsService } from '../../core/permissions.service';
import { ReviewsPageComponent, reviewFormErrors } from './reviews-page.component';

const review = (over: Partial<Record<string, unknown>> = {}) => ({
  id: 'r1', author: 'Asha K.', area: 'Palava', service: 'Wash + Iron', quote: 'Crisp shirts.',
  rating: 4, source: 'Google', sourceUrl: null, isPublished: true, sortOrder: 1, createdAt: '2026-12-01T00:00:00Z',
  ...over,
});

function setup(canManage: boolean) {
  TestBed.configureTestingModule({
    imports: [ReviewsPageComponent],
    providers: [
      provideHttpClient(), provideHttpClientTesting(),
      { provide: PermissionsService, useValue: { has: (k: string) => canManage || k === 'marketing.view' } },
    ],
  });
  const fixture = TestBed.createComponent(ReviewsPageComponent);
  fixture.detectChanges();
  const http = TestBed.inject(HttpTestingController);
  http.match((r) => r.url.endsWith('/api/services')).forEach((r) => r.flush({ data: [] }));
  return { fixture, http, el: fixture.nativeElement as HTMLElement };
}

describe('ReviewsPageComponent', () => {
  it('lists reviews with the real-reviews note and published count', () => {
    const { fixture, http, el } = setup(true);
    http.expectOne((r) => r.url.endsWith('/api/admin/testimonials')).flush({
      success: true, data: [review(), review({ id: 'r2', author: 'Ravi M.', isPublished: false })],
    });
    fixture.detectChanges();
    expect(el.textContent).toContain('Only add real reviews from real customers');
    expect(el.textContent).toContain('1 published');
    expect(el.textContent).toContain('Asha K.');
    expect(el.querySelector('[aria-label="4 out of 5 stars"]')).toBeTruthy();
    expect(el.textContent).toContain('+ Add review');
  });

  it('is read-only without marketing.manage', () => {
    const { fixture, http, el } = setup(false);
    http.expectOne((r) => r.url.endsWith('/api/admin/testimonials')).flush({ success: true, data: [review()] });
    fixture.detectChanges();
    expect(el.textContent).not.toContain('+ Add review');
    expect(el.textContent).not.toContain('Delete');
    expect(el.textContent).toContain('Published');
  });

  it('shows an empty state, never sample reviews', () => {
    const { fixture, http, el } = setup(true);
    http.expectOne((r) => r.url.endsWith('/api/admin/testimonials')).flush({ success: true, data: [] });
    fixture.detectChanges();
    expect(el.textContent).toContain('No reviews yet');
    expect(el.querySelector('table')).toBeNull();
  });

  it('validates the form like the API', () => {
    const ok = { author: 'Asha K.', area: '', service: '', quote: 'Great', rating: 5, source: '', sourceUrl: '', isPublished: false };
    expect(reviewFormErrors(ok)).toEqual([]);
    expect(reviewFormErrors({ ...ok, author: ' ' })).toContain('Author is required');
    expect(reviewFormErrors({ ...ok, quote: 'x'.repeat(601) })).toContain('Quote must be 600 characters or fewer');
    expect(reviewFormErrors({ ...ok, sourceUrl: 'http://g.co/x' })).toContain('Source link must start with https://');
    expect(reviewFormErrors({ ...ok, sourceUrl: 'https://g.co/kgs/abc' })).toEqual([]);
  });
});
