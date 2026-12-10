import { Component, OnInit, signal } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import {
  AdminCareItem,
  AdminCareItemPrice,
  AdminCareLevel,
  AdminCareLevels,
  CareLevelCode,
  CareLevelFeature,
  CatalogService,
  UpdateCareLevelsRequest,
} from './catalog.service';

/** Editable copy of one level (what the form binds to). */
interface LevelDraft {
  id: string | null;
  code: CareLevelCode;
  name: string;
  benefits: string;
  priceMultiplier: number | null;
  turnaroundHours: number | null;
  coinMultiplier: number | null;
  isDefault: boolean;
  badgeText: string;
  showBadge: boolean;
  isActive: boolean;
  features: CareLevelFeature[];
  imageUrl: string;
  autoMostChosen: boolean;
}

/**
 * Services → Care levels for one service. The owner turns care levels on,
 * edits the three levels (Regular / Premium / Premium Express) and can set
 * their own price for any single item at any level.
 */
@Component({
  selector: 'app-care-levels',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink],
  templateUrl: './care-levels.component.html',
  styleUrl: './care-levels.component.scss',
})
export class CareLevelsComponent implements OnInit {
  serviceId = '';
  data = signal<AdminCareLevels | null>(null);
  loading = signal(true);
  loadError = signal<string | null>(null);

  // Form state (plain fields so ngModel can bind straight to them).
  enabled = false;
  displayName = '';
  levels: LevelDraft[] = [];
  private savedSnapshot = '';

  saving = signal(false);
  saveError = signal<string | null>(null);
  saveOk = signal<string | null>(null);

  // Item price editing
  editKey = signal<string | null>(null); // `${garmentTypeId}:${code}`
  editValue: number | null = null;
  priceBusy = signal<string | null>(null);
  priceError = signal<string | null>(null);

  constructor(private route: ActivatedRoute, private catalog: CatalogService) {}

  ngOnInit(): void {
    this.serviceId = this.route.snapshot.paramMap.get('id') || '';
    this.load();
  }

  load(): void {
    this.loading.set(true);
    this.loadError.set(null);
    this.catalog.getCareLevels(this.serviceId).subscribe({
      next: (d) => {
        this.applyAll(d);
        this.loading.set(false);
      },
      error: (err) => {
        this.loadError.set(err?.error?.message || 'Could not load care levels.');
        this.loading.set(false);
      },
    });
  }

  private applyAll(d: AdminCareLevels): void {
    this.data.set(d);
    this.enabled = d.careLevelsEnabled;
    this.displayName = d.displayName || '';
    this.levels = d.levels.map((l) => this.toDraft(l));
    this.savedSnapshot = this.snapshot();
  }

  private toDraft(l: AdminCareLevel): LevelDraft {
    return {
      id: l.id,
      code: l.code,
      name: l.name,
      benefits: l.benefits || '',
      priceMultiplier: l.priceMultiplier,
      turnaroundHours: l.turnaroundHours,
      coinMultiplier: l.coinMultiplier,
      isDefault: l.isDefault,
      badgeText: l.badgeText || '',
      showBadge: l.showBadge,
      isActive: l.isActive,
      features: (l.features || []).map((f) => ({ ...f })),
      imageUrl: l.imageUrl || '',
      autoMostChosen: l.autoMostChosen,
    };
  }

  // ============ Included / not included list ============
  addFeature(l: LevelDraft): void {
    if (l.features.length >= 12) return;
    l.features.push({ label: '', included: true });
  }

  removeFeature(l: LevelDraft, i: number): void {
    l.features.splice(i, 1);
  }

  moveFeature(l: LevelDraft, i: number, dir: -1 | 1): void {
    const j = i + dir;
    if (j < 0 || j >= l.features.length) return;
    [l.features[i], l.features[j]] = [l.features[j], l.features[i]];
  }

  // ============ Picture ============
  uploading = signal<CareLevelCode | null>(null);

  uploadImage(l: LevelDraft, ev: Event): void {
    const input = ev.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    this.saveError.set(null);
    this.uploading.set(l.code);
    this.catalog.uploadCareLevelImage(this.serviceId, file).subscribe({
      next: (url) => {
        l.imageUrl = url;
        this.uploading.set(null);
      },
      error: (err) => {
        this.uploading.set(null);
        this.saveError.set(err?.error?.message || 'Could not upload the picture.');
      },
    });
  }

  private snapshot(): string {
    return JSON.stringify({ e: this.enabled, d: this.displayName, l: this.levels });
  }

  get dirty(): boolean {
    return this.snapshot() !== this.savedSnapshot;
  }

  get levelsSaved(): boolean {
    return this.levels.length > 0 && this.levels.every((l) => !!l.id);
  }

  setDefault(code: CareLevelCode): void {
    for (const l of this.levels) l.isDefault = l.code === code;
  }

  // ============ Save levels ============
  save(): void {
    this.saveError.set(null);
    this.saveOk.set(null);
    for (const l of this.levels) {
      if (!l.name.trim()) {
        this.saveError.set('Every level needs a name.');
        return;
      }
      if (l.priceMultiplier === null || l.priceMultiplier <= 0) {
        this.saveError.set(`${l.name}: enter a price multiplier above 0 (1 = today's price).`);
        return;
      }
      if (l.coinMultiplier === null || l.coinMultiplier < 0) {
        this.saveError.set(`${l.name}: enter a coins number (1 = normal coins, 2 = double).`);
        return;
      }
    }
    const body: UpdateCareLevelsRequest = {
      careLevelsEnabled: this.enabled,
      displayName: this.displayName.trim() || null,
      levels: this.levels.map((l) => ({
        code: l.code,
        name: l.name.trim(),
        benefits: l.benefits.trim() || null,
        priceMultiplier: Number(l.priceMultiplier),
        turnaroundHours:
          l.turnaroundHours === null || (l.turnaroundHours as unknown) === ''
            ? null
            : Math.round(Number(l.turnaroundHours)),
        coinMultiplier: Number(l.coinMultiplier),
        isDefault: l.isDefault,
        badgeText: l.badgeText.trim() || null,
        showBadge: l.showBadge,
        isActive: l.isActive,
        features: l.features
          .map((f) => ({ label: f.label.trim(), included: f.included }))
          .filter((f) => !!f.label),
        imageUrl: l.imageUrl.trim() || null,
        autoMostChosen: l.autoMostChosen,
      })),
    };
    this.saving.set(true);
    this.catalog.updateCareLevels(this.serviceId, body).subscribe({
      next: (d) => {
        this.applyAll(d);
        this.saving.set(false);
        this.saveOk.set('Saved. Customers see the new levels and prices right away.');
      },
      error: (err) => {
        this.saving.set(false);
        this.saveError.set(err?.error?.message || 'Could not save. Please try again.');
      },
    });
  }

  reset(): void {
    const d = this.data();
    if (d) this.applyAll(d);
    this.saveError.set(null);
    this.saveOk.set(null);
  }

  // ============ Price table helpers ============
  levelName(code: CareLevelCode): string {
    return this.levels.find((l) => l.code === code)?.name || code;
  }

  priceFor(item: AdminCareItem, code: CareLevelCode): AdminCareItemPrice | undefined {
    return item.prices.find((p) => p.code === code);
  }

  /** Whole rupees, halves rounded up — same as the API (₹19 × 1.15 → ₹22). */
  private roundRupees(v: number): number {
    return Math.round(v + 1e-9);
  }

  /** Live computed price using the multiplier currently typed in (before saving). */
  previewPrice(item: AdminCareItem, l: LevelDraft): number | null {
    const m = Number(l.priceMultiplier);
    if (!m || m <= 0) return null;
    const mult = Math.round(m * 100) / 100; // API keeps 2 decimals
    return this.roundRupees(item.basePrice * mult);
  }

  /** Price per piece for items with no garment type, at the typed multiplier. */
  previewPerPiece(l: LevelDraft): number | null {
    const d = this.data();
    const m = Number(l.priceMultiplier);
    if (!d || !m || m <= 0) return null;
    return this.roundRupees(d.pricePerPiece * (Math.round(m * 100) / 100));
  }

  /** True when the computed price shown is a preview of unsaved changes. */
  isPreviewChanged(item: AdminCareItem, l: LevelDraft): boolean {
    const p = this.priceFor(item, l.code);
    const prev = this.previewPrice(item, l);
    return !!p && prev !== null && prev !== p.computedPrice;
  }

  cellKey(item: AdminCareItem, code: CareLevelCode): string {
    return `${item.garmentTypeId}:${code}`;
  }

  startEdit(item: AdminCareItem, l: LevelDraft): void {
    if (!l.id) return;
    const p = this.priceFor(item, l.code);
    this.priceError.set(null);
    this.editValue = p ? p.price : this.previewPrice(item, l);
    this.editKey.set(this.cellKey(item, l.code));
  }

  cancelEdit(): void {
    this.editKey.set(null);
    this.editValue = null;
  }

  saveCell(item: AdminCareItem, l: LevelDraft): void {
    const v = this.editValue;
    if (v === null || (v as unknown) === '' || Number(v) < 0) {
      this.priceError.set('Enter a price of ₹0 or more.');
      return;
    }
    this.sendPrice(item, l.code, Number(v));
  }

  useComputed(item: AdminCareItem, code: CareLevelCode): void {
    this.sendPrice(item, code, null);
  }

  private sendPrice(item: AdminCareItem, code: CareLevelCode, price: number | null): void {
    const key = this.cellKey(item, code);
    this.priceBusy.set(key);
    this.priceError.set(null);
    this.catalog.setCareItemPrice(this.serviceId, code, item.garmentTypeId, price).subscribe({
      next: (d) => {
        // Refresh only the price table so unsaved level edits are kept.
        const cur = this.data();
        this.data.set(cur ? { ...cur, items: d.items } : d);
        this.priceBusy.set(null);
        this.cancelEdit();
      },
      error: (err) => {
        this.priceBusy.set(null);
        this.priceError.set(err?.error?.message || 'Could not update the price.');
      },
    });
  }

  overrideCount(): number {
    const d = this.data();
    if (!d) return 0;
    return d.items.reduce(
      (n, i) => n + i.prices.filter((p) => p.overridePrice !== null).length,
      0
    );
  }
}
