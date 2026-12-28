import { Component, DestroyRef, ElementRef, HostListener, OnInit, ViewChild, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, Router, RouterLink } from '@angular/router';
import { CatalogService } from '../catalog/catalog.service';
import { PermissionsService } from '../../core/permissions.service';
import { BrandLogoCardComponent } from './brand-logo-card.component';
import { CoinConversionCardComponent } from './coin-conversion-card.component';
import { SettingRowComponent } from './setting-row.component';
import { SettingsStore } from './settings-store.service';
import {
  ALSO_HERE, CATEGORIES, CATEGORY_OF_SECTION, Category, Field, Group, PageLink, RELATED_PAGES, SECRET_FIELDS,
  Section, WHERE_CLASS, Where, display, groupAnchor, resolveAnchor,
} from './settings-schema';

/** A card with only the groups / fields that match the search. */
interface ShownSection { s: Section; groups: { g: Group; anchor: string | null; fields: Field[] }[]; whole: boolean; }
interface ShownCategory { c: Category; sections: ShownSection[]; count: number; }

/** 24×24 outline icons for the category tiles. */
const ICONS: Record<string, string> = {
  store: 'M3 9l1.5-5h15L21 9 M3 9h18v11H3z M9 20v-6h6v6',
  truck: 'M1 3h15v13H1z M16 8h4l3 3v5h-7z M5.5 21a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z M18.5 21a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z',
  wallet: 'M21 12V7H5a2 2 0 0 1 0-4h14v4 M3 5v14a2 2 0 0 0 2 2h16v-5 M18 12a2 2 0 0 0 0 4h4v-4z',
  gift: 'M20 12v10H4V12 M2 7h20v5H2z M12 22V7 M12 7H7.5a2.5 2.5 0 0 1 0-5C11 2 12 7 12 7z M12 7h4.5a2.5 2.5 0 0 0 0-5C13 2 12 7 12 7z',
  phone: 'M7 2h10a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z M11 18h2',
  bell: 'M18 8A6 6 0 0 0 6 8c0 7-3 9-3 9h18s-3-2-3-9 M13.7 21a2 2 0 0 1-3.4 0',
  mail: 'M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z M22 6l-10 7L2 6',
  link: 'M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7 M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7',
  search: 'M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z M21 21l-4.3-4.3',
};

/**
 * Settings, by category. /settings is the home (tiles + search across every
 * setting); /settings/:category is one category's cards. Values live in
 * SettingsStore so edits survive moving between categories; the save bar
 * saves only what changed.
 */
@Component({
  selector: 'app-settings-page',
  standalone: true,
  imports: [CommonModule, FormsModule, RouterLink, BrandLogoCardComponent, CoinConversionCardComponent, SettingRowComponent],
  template: `
    <div class="page">
      <!-- ───────────── Home ───────────── -->
      <ng-container *ngIf="!category(); else catPage">
        <header class="top">
          <h1>Settings</h1>
          <p class="sub">Pick a category, or search. Every setting shows where it is used.</p>
        </header>

        <div class="bigsearch" role="search">
          <svg viewBox="0 0 24 24" aria-hidden="true"><path [attr.d]="icons['search']"></path></svg>
          <input #searchBox type="search" [ngModel]="query()" (ngModelChange)="setQuery($event)"
            placeholder="Search all settings — e.g. “referral”, “GST”, “quiet hours”, “75”"
            aria-label="Search all settings" aria-keyshortcuts="/" />
          <kbd aria-hidden="true">/</kbd>
        </div>

        <p *ngIf="!store.loaded()" class="muted">Loading…</p>
        <p *ngIf="store.loadFailed()" class="warnline">Could not load the current values. What you see are the defaults; check your connection before saving.</p>

        <ng-container *ngIf="store.loaded()">
          <ng-container *ngIf="query().trim(); else tiles">
            <ng-container *ngTemplateOutlet="results; context: { $implicit: allResults(), global: true }"></ng-container>
          </ng-container>
        </ng-container>

        <ng-template #tiles>
          <ul class="tiles" aria-label="Settings categories">
            <li *ngFor="let c of store.categoriesShown(); trackBy: trackCat">
              <a class="tile" [routerLink]="['/settings', c.slug]">
                <span class="tile-h">
                  <span class="ico"><svg viewBox="0 0 24 24" aria-hidden="true"><path [attr.d]="icons[c.icon]"></path></svg></span>
                  <span class="tile-name">{{ c.name }}</span>
                  <span class="dot" *ngIf="catDirty(c)" title="Unsaved changes" aria-label="has unsaved changes"></span>
                </span>
                <span class="tile-about">{{ c.about }}</span>
                <ul class="tile-list">
                  <li *ngFor="let s of store.sectionsOf(c)">{{ s.title }}</li>
                </ul>
                <span class="tile-count">{{ countOf(c) }} {{ countOf(c) === 1 ? 'setting' : 'settings' }} →</span>
              </a>
            </li>
          </ul>

          <section class="also" aria-labelledby="also-h" *ngIf="alsoHere().length">
            <h2 id="also-h">Also here</h2>
            <p class="muted">These have their own pages.</p>
            <div class="chips">
              <a *ngFor="let l of alsoHere()" class="linkchip" [routerLink]="l.route">{{ l.label }} →</a>
            </div>
          </section>
        </ng-template>
      </ng-container>

      <!-- ───────────── One category ───────────── -->
      <ng-template #catPage>
        <div class="catlayout" *ngIf="category() as c">
          <nav class="rail" aria-label="Settings categories">
            <a routerLink="/settings" class="back">← All settings</a>
            <a *ngFor="let x of store.categoriesShown(); trackBy: trackCat" class="tab" [routerLink]="['/settings', x.slug]"
              [class.active]="x.slug === c.slug" [attr.aria-current]="x.slug === c.slug ? 'page' : null">
              <span>{{ x.name }}</span>
              <span class="dot" *ngIf="catDirty(x)" title="Unsaved changes" aria-label="has unsaved changes"></span>
            </a>
          </nav>

          <main class="main">
            <nav class="crumb" aria-label="Breadcrumb"><a routerLink="/settings">Settings</a> <span aria-hidden="true">›</span> <span aria-current="page">{{ c.name }}</span></nav>
            <h1>{{ c.name }}</h1>
            <p class="sub">{{ c.about }}</p>
            <div class="catsearch" role="search">
              <svg viewBox="0 0 24 24" aria-hidden="true"><path [attr.d]="icons['search']"></path></svg>
              <input #searchBox type="search" [ngModel]="query()" (ngModelChange)="setQuery($event)"
                [placeholder]="'Search in ' + c.name" [attr.aria-label]="'Search in ' + c.name" aria-keyshortcuts="/" />
            </div>

            <p *ngIf="!store.loaded()" class="muted">Loading…</p>
            <p *ngIf="store.loadFailed()" class="warnline">Could not load the current values. What you see are the defaults; check your connection before saving.</p>

            <ng-container *ngIf="store.loaded()">
              <ng-container *ngIf="catShown() as shown">
                <ng-container *ngFor="let ss of shown.sections; trackBy: trackShown">
                  <ng-container *ngTemplateOutlet="card; context: { $implicit: ss }"></ng-container>
                </ng-container>
                <p class="empty" *ngIf="query().trim() && shown.sections.length === 0">Nothing in {{ c.name }} matches “{{ query().trim() }}”.</p>
              </ng-container>
              <p class="elsewhere" *ngIf="query().trim() && otherMatches() > 0">
                {{ otherMatches() }} more {{ otherMatches() === 1 ? 'match' : 'matches' }} in other categories.
                <a routerLink="/settings" [queryParams]="{ q: query().trim() }">Search all settings →</a>
              </p>

              <section class="sec" *ngIf="catLinks().length && !query().trim()" aria-labelledby="links-h">
                <h2 id="links-h">Offers have their own pages</h2>
                <p class="blurb">Coupons, gift cards, banners, ribbons and the welcome popup are set up on these pages.</p>
                <div class="linkgrid">
                  <a *ngFor="let l of catLinks()" class="linkcard" [routerLink]="l.route">
                    <b>{{ l.label }} →</b><span>{{ l.about }}</span>
                  </a>
                </div>
              </section>
            </ng-container>
          </main>

          <aside class="toc" aria-label="On this page" *ngIf="store.loaded() && !query().trim()">
            <h2>On this page</h2>
            <ul>
              <li *ngFor="let s of store.sectionsOf(c)">
                <a [routerLink]="[]" [fragment]="s.id" [class.dirty]="store.sectionDirty(s)">{{ s.title }}</a>
                <ul *ngIf="tocGroups(s).length">
                  <li *ngFor="let g of tocGroups(s)"><a class="sub" [routerLink]="[]" [fragment]="g.anchor">{{ g.title }}</a></li>
                </ul>
              </li>
            </ul>
          </aside>
        </div>
      </ng-template>

      <!-- ───────────── Search results (grouped by category) ───────────── -->
      <ng-template #results let-res>
        <p class="muted" role="status">{{ resultCount(res) }} {{ resultCount(res) === 1 ? 'setting matches' : 'settings match' }} “{{ query().trim() }}”.</p>
        <section class="rescat" *ngFor="let rc of res; trackBy: trackShownCat" [attr.aria-labelledby]="'rc-' + rc.c.slug">
          <div class="rescat-h">
            <h2 [id]="'rc-' + rc.c.slug">{{ rc.c.name }}</h2>
            <a [routerLink]="['/settings', rc.c.slug]">Open in {{ rc.c.name }} →</a>
          </div>
          <ng-container *ngFor="let ss of rc.sections; trackBy: trackShown">
            <ng-container *ngTemplateOutlet="card; context: { $implicit: ss, inSearch: true }"></ng-container>
          </ng-container>
        </section>
        <section class="related" *ngIf="relatedPages().length" aria-labelledby="rel-h">
          <h2 id="rel-h">Related pages</h2>
          <div class="linkgrid">
            <a *ngFor="let l of relatedPages()" class="linkcard" [routerLink]="l.route" [fragment]="l.fragment">
              <b>{{ l.label }} →</b><span>{{ l.about }}</span>
            </a>
          </div>
        </section>
        <p class="empty" *ngIf="res.length === 0 && relatedPages().length === 0">No setting matches “{{ query().trim() }}”. Try a shorter word.</p>
      </ng-template>

      <!-- ───────────── One card ───────────── -->
      <ng-template #card let-ss let-inSearch="inSearch">
        <section class="sec" [id]="inSearch ? null : ss.s.id" [attr.aria-labelledby]="'h-' + ss.s.id">
          <div class="sec-h">
            <h2 [id]="'h-' + ss.s.id">{{ ss.s.title }}</h2>
            <span class="tag" *ngIf="store.sectionDirty(ss.s)">Unsaved</span>
          </div>
          <p class="blurb">{{ ss.s.blurb }}</p>
          <p class="where">
            <span class="where-l">Shows in</span>
            <span *ngFor="let w of ss.s.shows" class="chip" [ngClass]="whereClass(w)">{{ w }}</span>
          </p>

          <app-brand-logo-card *ngIf="ss.s.special === 'brand-logo'"></app-brand-logo-card>

          <div class="linkbox" *ngIf="ss.s.special === 'care-levels'">
            <div>
              <b>Ironing levels are set on the Care levels page</b>
              <span>Names, prices and pictures of each ironing level, and the pop-up customers see when they choose one while booking, are all edited on the service’s Care levels page.</span>
            </div>
            <button type="button" class="btn primary" (click)="openCareLevels()" [disabled]="openingCare">{{ openingCare ? 'Opening…' : 'Open Care levels →' }}</button>
          </div>

          <div class="callout" *ngIf="ss.s.special === 'ribbon-callout' && showRibbonCallout()">
            <div>
              <b>Looking for the offer ribbon at the top of the app?</b>
              <span>Offer ribbons (the gold bar and scrolling ticker on Home, Services and Summary) have their own page. Two or more live ribbons scroll as one ticker.</span>
            </div>
            <a routerLink="/offer-ribbons" class="btn ghost">Open Offer ribbons →</a>
          </div>

          <div class="group" *ngFor="let gg of ss.groups; let first = first" [id]="!inSearch && gg.anchor ? gg.anchor : null" [class.first]="first">
            <h3 *ngIf="gg.g.title">{{ gg.g.title }}</h3>
            <ul class="explain" *ngIf="gg.g.explain && (ss.whole || !query().trim())">
              <li *ngFor="let e of gg.g.explain"><b>{{ e[0] }}</b><span>{{ e[1] }}</span></li>
            </ul>
            <p class="note" *ngIf="gg.g.note && (ss.whole || !query().trim())">{{ gg.g.note }}</p>
            <app-setting-row *ngFor="let f of gg.fields; trackBy: trackKey" [f]="f" [section]="ss.s"></app-setting-row>
          </div>

          <app-coin-conversion-card *ngIf="ss.s.special === 'coin-conversion' && !query().trim()"></app-coin-conversion-card>
        </section>
      </ng-template>

      <!-- ───────────── Save bar ───────────── -->
      <div class="savebar" [class.show]="store.dirtyCount() > 0 || store.savedMsg() || store.errorMsg()" role="region" aria-label="Unsaved changes">
        <span class="status" role="status">
          <span class="err" *ngIf="store.errorMsg()">{{ store.errorMsg() }}</span>
          <span class="ok" *ngIf="!store.errorMsg() && store.savedMsg() && store.dirtyCount() === 0">{{ store.savedMsg() }}</span>
          <ng-container *ngIf="!store.errorMsg() && store.dirtyCount() > 0">
            <b>{{ store.dirtyCount() }} unsaved {{ store.dirtyCount() === 1 ? 'change' : 'changes' }}</b>
            <span class="list"> · {{ dirtyList() }}</span>
          </ng-container>
        </span>
        <button class="btn ghost" type="button" (click)="discard()" [disabled]="store.saving() || store.dirtyCount() === 0">Discard</button>
        <button class="btn primary" type="button" (click)="save()" [disabled]="store.saving() || store.dirtyCount() === 0">{{ store.saving() ? 'Saving…' : 'Save changes' }}</button>
      </div>
    </div>
  `,
  styles: [`
    :host { display: block; }
    .page { padding: 24px 24px 110px; max-width: 1320px; color: var(--text); }
    h1 { margin: 0 0 4px; font-size: 24px; color: var(--text-strong); }
    .sub { margin: 0 0 14px; color: var(--text-muted); }
    .muted { color: var(--text-muted); font-size: 13.5px; margin: 6px 0; }
    .warnline { color: var(--warn-text); font-size: 13.5px; }
    a { color: var(--accent-text); }
    svg { width: 20px; height: 20px; fill: none; stroke: currentColor; stroke-width: 1.8; stroke-linecap: round; stroke-linejoin: round; flex: none; }

    .bigsearch, .catsearch { display: flex; align-items: center; gap: 10px; background: var(--input-bg); border: 1px solid var(--border-strong); border-radius: 14px; padding: 0 14px; color: var(--text-muted); }
    .bigsearch { max-width: 760px; min-height: 54px; margin-bottom: 22px; }
    .catsearch { max-width: 520px; min-height: 42px; margin-bottom: 16px; border-radius: 10px; }
    .bigsearch input, .catsearch input { flex: 1; border: 0; outline: 0; background: transparent; color: var(--text); font: inherit; font-size: 16px; min-height: 40px; }
    .catsearch input { font-size: 14px; }
    .bigsearch:focus-within, .catsearch:focus-within { outline: 3px solid var(--accent); outline-offset: 1px; }
    kbd { font: inherit; font-size: 12px; border: 1px solid var(--border-strong); border-radius: 6px; padding: 1px 7px; color: var(--text-dim); }

    .tiles { list-style: none; margin: 0 0 26px; padding: 0; display: grid; grid-template-columns: repeat(auto-fill, minmax(270px, 1fr)); gap: 14px; }
    .tile { display: flex; flex-direction: column; gap: 6px; height: 100%; padding: 16px 18px; background: var(--surface); border: 1px solid var(--border); border-radius: 14px; text-decoration: none; color: var(--text); transition: border-color .15s, transform .15s; }
    .tile:hover { border-color: var(--accent); transform: translateY(-1px); }
    .tile:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
    .tile-h { display: flex; align-items: center; gap: 10px; }
    .ico { width: 36px; height: 36px; border-radius: 10px; display: grid; place-items: center; background: rgba(var(--accent-rgb), .14); color: var(--accent-text); }
    .tile-name { font-weight: 700; font-size: 16px; color: var(--text-strong); flex: 1; }
    .tile-about { font-size: 13px; color: var(--text-muted); }
    .tile-list { margin: 4px 0 0; padding-left: 18px; font-size: 13px; color: var(--text-soft); display: grid; gap: 2px; }
    .tile-count { margin-top: auto; padding-top: 8px; font-size: 12.5px; font-weight: 700; color: var(--accent-text); }
    .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--warn); flex: none; }

    .also h2, .related h2 { font-size: 15px; margin: 0 0 2px; color: var(--text-strong); }
    .chips { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 8px; }
    .linkchip { display: inline-flex; align-items: center; min-height: 36px; padding: 0 14px; border-radius: 999px; border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); text-decoration: none; font-size: 13.5px; font-weight: 600; }
    .linkchip:hover { border-color: var(--accent); }
    .linkchip:focus-visible, .linkcard:focus-visible, .tab:focus-visible, .back:focus-visible, .toc a:focus-visible, .btn:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }

    .catlayout { display: grid; grid-template-columns: 220px minmax(0, 1fr) 200px; gap: 22px; align-items: start; }
    .rail { position: sticky; top: 16px; display: flex; flex-direction: column; gap: 2px; background: var(--surface); border: 1px solid var(--border); border-radius: 14px; padding: 8px; }
    .back { display: block; padding: 8px 12px 10px; font-size: 13px; font-weight: 700; text-decoration: none; border-bottom: 1px solid var(--border); margin-bottom: 4px; }
    .tab { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-height: 38px; padding: 0 12px; border-radius: 10px; color: var(--text); text-decoration: none; font-size: 13.5px; font-weight: 600; }
    .tab:hover { background: rgba(var(--accent-rgb), .1); }
    .tab.active { background: var(--brand); color: #fff; }
    .main { min-width: 0; display: flex; flex-direction: column; }
    .crumb { font-size: 12.5px; color: var(--text-muted); margin-bottom: 6px; }
    .crumb a { text-decoration: none; font-weight: 600; }
    .toc { position: sticky; top: 16px; font-size: 13px; }
    .toc h2 { font-size: 11.5px; text-transform: uppercase; letter-spacing: .06em; color: var(--text-dim); margin: 4px 0 8px; }
    .toc ul { list-style: none; margin: 0; padding: 0; display: grid; gap: 2px; }
    .toc ul ul { padding-left: 12px; margin: 2px 0 4px; }
    .toc a { display: block; padding: 4px 8px; border-radius: 6px; color: var(--text-soft); text-decoration: none; border-left: 2px solid transparent; }
    .toc a.sub { font-size: 12.5px; color: var(--text-muted); }
    .toc a:hover { color: var(--text-strong); border-left-color: var(--accent); }
    .toc a.dirty::after { content: ' ●'; color: var(--warn); font-size: 10px; }

    .sec { background: var(--surface); color: var(--text); border: 1px solid var(--border); border-radius: 14px; padding: 18px 22px; margin-bottom: 16px; scroll-margin-top: 16px; }
    .sec:target, .group:target { box-shadow: 0 0 0 2px var(--accent); }
    .sec-h { display: flex; align-items: center; gap: 10px; }
    .sec h2 { margin: 0; font-size: 18px; color: var(--text-strong); }
    .tag { font-size: 11px; font-weight: 700; padding: 1px 7px; border-radius: 999px; background: rgba(245, 158, 11, .16); color: var(--warn-text); border: 1px solid rgba(245, 158, 11, .4); }
    .blurb { margin: 4px 0 8px; color: var(--text-muted); font-size: 14px; }
    .where { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; margin: 0 0 6px; }
    .where-l { font-size: 12px; color: var(--text-dim); font-weight: 600; }
    .chip { display: inline-flex; align-items: center; height: 22px; padding: 0 9px; border-radius: 999px; font-size: 12px; font-weight: 600; border: 1px solid transparent; }
    .w-cust { background: rgba(41, 182, 196, .14); color: var(--accent-text); border-color: rgba(41, 182, 196, .35); }
    .w-ops { background: rgba(245, 158, 11, .14); color: var(--warn-text); border-color: rgba(245, 158, 11, .35); }
    .w-web { background: rgba(168, 85, 247, .14); color: var(--purple-text); border-color: rgba(168, 85, 247, .35); }
    .w-bill { background: rgba(16, 185, 129, .14); color: var(--success-text); border-color: rgba(16, 185, 129, .35); }
    .w-admin { background: rgba(var(--line-rgb), .14); color: var(--text-soft); border-color: rgba(var(--line-rgb), .35); }
    .group { border-top: 1px solid var(--border); margin-top: 12px; padding-top: 4px; scroll-margin-top: 16px; border-radius: 4px; }
    .group.first { border-top: 0; margin-top: 4px; }
    h3 { margin: 14px 0 2px; font-size: 13px; text-transform: uppercase; letter-spacing: .05em; color: var(--accent-text); }
    .explain { list-style: none; margin: 10px 0 6px; padding: 0; display: grid; gap: 8px; }
    .explain li { display: grid; grid-template-columns: 90px 1fr; gap: 10px; align-items: baseline; padding: 10px 12px; border: 1px solid var(--border); border-radius: 10px; background: var(--card); font-size: 13.5px; line-height: 1.45; }
    .explain b { color: var(--accent-text); }
    .note { margin: 4px 0; font-size: 13px; color: var(--text-muted); background: var(--card); border-radius: 8px; padding: 8px 10px; }
    .linkbox, .callout { display: flex; align-items: center; justify-content: space-between; gap: 14px; flex-wrap: wrap; border-radius: 12px; padding: 14px 16px; margin: 10px 0 4px; }
    .linkbox { background: var(--card); border: 1px solid var(--border); }
    .callout { background: rgba(245, 158, 11, .08); border: 1px solid rgba(245, 158, 11, .35); }
    .linkbox div, .callout div { display: flex; flex-direction: column; gap: 3px; font-size: 13.5px; color: var(--text-muted); max-width: 560px; }
    .linkbox b, .callout b { font-size: 14.5px; color: var(--text-strong); }
    .linkgrid { display: grid; grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); gap: 10px; margin-top: 10px; }
    .linkcard { display: flex; flex-direction: column; gap: 2px; padding: 12px 14px; border: 1px solid var(--border); border-radius: 12px; background: var(--card); text-decoration: none; color: var(--text-muted); font-size: 13px; }
    .linkcard b { color: var(--accent-text); font-size: 14px; }
    .linkcard:hover { border-color: var(--accent); }
    .rescat { margin-bottom: 18px; }
    .rescat-h { display: flex; align-items: baseline; justify-content: space-between; gap: 12px; flex-wrap: wrap; margin: 16px 0 8px; }
    .rescat-h h2 { font-size: 13px; text-transform: uppercase; letter-spacing: .06em; color: var(--text-dim); margin: 0; }
    .rescat-h a { font-size: 13px; font-weight: 700; text-decoration: none; }
    .related { margin-top: 10px; }
    .empty, .elsewhere { color: var(--text-muted); }
    .btn { min-height: 40px; padding: 0 16px; border-radius: 10px; font: inherit; font-weight: 600; cursor: pointer; border: 1px solid transparent; text-decoration: none; display: inline-flex; align-items: center; }
    .btn.primary { background: var(--brand); color: #fff; }
    .btn.ghost { background: transparent; color: var(--accent-text); border-color: var(--border-strong); }
    .btn:disabled { opacity: .5; cursor: default; }
    .savebar { position: fixed; left: 50%; bottom: 16px; transform: translate(-50%, 160%); transition: transform .2s ease-out; z-index: 50;
      display: flex; align-items: center; gap: 10px; background: var(--surface); color: var(--text); border: 1px solid var(--border-strong); border-radius: 14px;
      padding: 10px 12px 10px 16px; box-shadow: 0 10px 30px rgba(var(--shadow-rgb), .3); width: max-content; max-width: calc(100vw - 32px); }
    .savebar.show { transform: translate(-50%, 0); }
    .status { font-size: 14px; min-width: 150px; max-width: 560px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .status .list { color: var(--text-muted); }
    .ok { color: var(--success-text); } .err { color: var(--danger-text); white-space: normal; }
    @media (max-width: 1180px) {
      .catlayout { grid-template-columns: 210px minmax(0, 1fr); }
      .toc { display: none; }
    }
    @media (max-width: 860px) {
      .page { padding: 16px 14px 120px; }
      .catlayout { grid-template-columns: 1fr; }
      .rail { position: static; flex-direction: row; flex-wrap: wrap; }
      .back { width: 100%; }
      .savebar { flex-wrap: wrap; }
      .status { white-space: normal; }
    }
    @media (prefers-reduced-motion: reduce) { .savebar, .tile { transition: none; } }
  `],
})
export class SettingsPageComponent implements OnInit {
  readonly icons = ICONS;
  private route = inject(ActivatedRoute);
  private router = inject(Router);
  private destroyRef = inject(DestroyRef);
  private host = inject(ElementRef);
  @ViewChild('searchBox') private searchBox?: ElementRef<HTMLInputElement>;

  /** The open category, or null on the home page. */
  readonly category = signal<Category | null>(null);
  readonly query = signal('');
  private fragment: string | null = null;
  openingCare = false;

  constructor(public store: SettingsStore, private catalog: CatalogService, private perms: PermissionsService) {}

  ngOnInit(): void {
    this.store.load(true).subscribe(() => this.scrollToFragment());

    this.route.paramMap.pipe(takeUntilDestroyed(this.destroyRef)).subscribe((p) => {
      const slug = p.get('category');
      if (!slug) { this.category.set(null); return; }
      const c = CATEGORIES.find((x) => x.slug === slug);
      if (!c || this.store.sectionsOf(c).length === 0) {
        // Old ids used as a path (/settings/coins) still land on the right card.
        const r = resolveAnchor(slug);
        this.router.navigate(r ? ['/settings', r.slug] : ['/settings'], { replaceUrl: true, fragment: r?.anchor });
        return;
      }
      if (this.category()?.slug !== c.slug) this.query.set('');
      this.category.set(c);
    });

    this.route.queryParamMap.pipe(takeUntilDestroyed(this.destroyRef)).subscribe((q) => {
      const term = q.get('q');
      if (term != null && term !== this.query()) this.query.set(term);
      // Old links: /settings?tab=orders → the right category.
      const tab = q.get('tab');
      if (tab && !this.route.snapshot.paramMap.get('category')) this.redirectOld(tab);
    });

    this.route.fragment.pipe(takeUntilDestroyed(this.destroyRef)).subscribe((f) => {
      this.fragment = f;
      if (!f) return;
      if (!this.route.snapshot.paramMap.get('category')) { this.redirectOld(f); return; }
      this.scrollToFragment();
    });
  }

  /** /settings#coins or ?tab=referral → /settings/{category}#{card}. */
  private redirectOld(raw: string): void {
    const r = resolveAnchor(raw);
    if (!r) return;
    const c = CATEGORIES.find((x) => x.slug === r.slug)!;
    if (this.store.sectionsOf(c).length === 0) return;
    this.router.navigate(['/settings', r.slug], { replaceUrl: true, fragment: r.anchor });
  }

  private scrollToFragment(): void {
    const f = this.fragment;
    if (!f || !this.store.loaded()) return;
    setTimeout(() => {
      const el = (this.host.nativeElement as HTMLElement).querySelector<HTMLElement>(`[id="${CSS.escape(f)}"]`);
      if (!el) return;
      el.scrollIntoView({ block: 'start', behavior: 'smooth' });
      el.setAttribute('tabindex', '-1');
      el.focus({ preventScroll: true });
    }, 30);
  }

  setQuery(v: string): void {
    this.query.set(v ?? '');
    // Keep ?q= in the address on the home page so a search can be shared.
    if (!this.category()) {
      this.router.navigate([], { relativeTo: this.route, queryParams: { q: (v ?? '').trim() || null }, replaceUrl: true });
    }
  }

  /** "/" jumps to the search box (unless typing somewhere already). */
  @HostListener('document:keydown', ['$event'])
  onKey(e: KeyboardEvent): void {
    if (e.key !== '/' || e.ctrlKey || e.metaKey || e.altKey) return;
    const t = e.target as HTMLElement | null;
    if (t && (t.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(t.tagName))) return;
    e.preventDefault();
    this.searchBox?.nativeElement.focus();
  }

  @HostListener('window:beforeunload', ['$event'])
  warnUnsaved(e: BeforeUnloadEvent): void {
    if (this.store.dirtyCount() > 0) e.preventDefault();
  }

  // ── Search ──────────────────────────────────────────────────────────────

  private groupsOf(s: Section): Group[] {
    return s.special === 'secrets' ? [{ fields: SECRET_FIELDS }] : s.groups;
  }

  /** The text one setting is found by: label, help, key, card, group and current value. */
  private haystack(f: Field, s: Section, g: Group, c: Category): string {
    const v = f.secret ? '' : display(f, `${this.store.model[f.key] ?? ''}`);
    return `${f.label} ${f.hint} ${f.key} ${s.title} ${g.title ?? ''} ${c.name} ${v} ${f.unit ?? ''}`.toLowerCase();
  }

  /**
   * Cards of a category narrowed to the search. Built only when the query,
   * category or loaded values change, never on each keystroke in a field, so
   * the inputs stay put while you type.
   */
  private filter(c: Category, q: string): ShownCategory {
    const sections: ShownSection[] = [];
    let count = 0;
    for (const s of this.store.sectionsOf(c)) {
      const cardText = `${s.title} ${s.blurb}`.toLowerCase();
      const whole = !q || cardText.includes(q);
      const groups = this.groupsOf(s)
        .map((g) => ({
          g,
          anchor: g.title ? groupAnchor(s.id, g.title) : null,
          fields: whole || (g.title ?? '').toLowerCase().includes(q) ? g.fields : g.fields.filter((f) => this.haystack(f, s, g, c).includes(q)),
        }))
        .filter((x) => x.fields.length > 0 || !q);
      const n = groups.reduce((a, x) => a + x.fields.length, 0);
      if (!q || n > 0 || (whole && s.special)) {
        sections.push({ s, groups, whole });
        count += n + (s.special && s.special !== 'secrets' && s.special !== 'ribbon-callout' ? 1 : 0);
      }
    }
    return { c, sections, count };
  }

  readonly allResults = computed<ShownCategory[]>(() => {
    this.store.loaded();
    const q = this.query().trim().toLowerCase();
    if (!q) return [];
    return this.store.categoriesShown().map((c) => this.filter(c, q)).filter((x) => x.sections.length > 0);
  });

  readonly catShown = computed<ShownCategory | null>(() => {
    this.store.loaded();
    const c = this.category();
    return c ? this.filter(c, this.query().trim().toLowerCase()) : null;
  });

  /** On a category page: how many settings elsewhere match too. */
  readonly otherMatches = computed(() => {
    this.store.loaded();
    const c = this.category();
    const q = this.query().trim().toLowerCase();
    if (!c || !q) return 0;
    return this.store.categoriesShown().filter((x) => x.slug !== c.slug).reduce((a, x) => a + this.filter(x, q).count, 0);
  });

  readonly relatedPages = computed<PageLink[]>(() => {
    const q = this.query().trim().toLowerCase();
    if (q.length < 2) return [];
    const words = q.split(/\s+/);
    return RELATED_PAGES.filter((l) => this.perms.has(l.perm) &&
      words.every((w) => `${l.label} ${l.about} ${l.words ?? ''}`.toLowerCase().includes(w)));
  });

  resultCount(res: ShownCategory[]): number { return res.reduce((a, x) => a + x.count, 0); }

  readonly showRibbonCallout = computed(() => {
    const q = this.query().trim().toLowerCase();
    return !q || /ribbon|offer|ticker|banner|scroll/.test(q);
  });

  // ── Page bits ───────────────────────────────────────────────────────────

  countOf(c: Category): number {
    return this.store.sectionsOf(c).reduce((a, s) =>
      a + this.groupsOf(s).reduce((b, g) => b + g.fields.length, 0) + (s.special === 'brand-logo' || s.special === 'care-levels' ? 1 : 0), 0);
  }

  catDirty(c: Category): boolean { return this.store.sectionsOf(c).some((s) => this.store.sectionDirty(s)); }

  /** Sub-links in "On this page" for cards with several titled groups (Rewards). */
  tocGroups(s: Section): { title: string; anchor: string }[] {
    const titled = s.groups.filter((g) => g.title);
    return titled.length >= 3 ? titled.map((g) => ({ title: g.title!, anchor: groupAnchor(s.id, g.title!) })) : [];
  }

  catLinks(): PageLink[] { return (this.category()?.links ?? []).filter((l) => this.perms.has(l.perm)); }
  alsoHere(): PageLink[] { return ALSO_HERE.filter((l) => this.perms.has(l.perm)); }

  dirtyList(): string {
    const labels = this.store.dirtyFields().map((f) => f.label);
    return labels.length <= 3 ? labels.join(', ') : `${labels.slice(0, 3).join(', ')} and ${labels.length - 3} more`;
  }

  whereClass(w: Where): string { return WHERE_CLASS[w]; }
  trackCat = (_: number, c: Category) => c.slug;
  trackShownCat = (_: number, x: ShownCategory) => x.c.slug;
  trackShown = (_: number, x: ShownSection) => x.s.id;
  trackKey = (_: number, f: Field) => f.key;

  discard(): void { this.store.discard(); }

  save(): void {
    this.store.save().subscribe((r) => {
      if (r.ok || !r.badKey) return;
      const sec = CATEGORY_OF_SECTION.get(this.sectionIdOf(r.badKey));
      const focus = () => setTimeout(() => document.getElementById(r.badKey!)?.focus(), 60);
      // Show the bad setting: open its category unless it is already on screen.
      if (document.getElementById(r.badKey!)) { focus(); return; }
      if (sec) {
        this.query.set('');
        this.router.navigate(['/settings', sec.slug], { fragment: this.sectionIdOf(r.badKey!) }).then(focus);
      }
    });
  }

  private sectionIdOf(key: string): string {
    for (const c of CATEGORIES) for (const id of c.sections) {
      const s = this.store.sectionsOf(c).find((x) => x.id === id);
      if (s && this.groupsOf(s).some((g) => g.fields.some((f) => f.key === key))) return s.id;
    }
    return '';
  }

  /** Open the Care levels page of the service that uses ironing levels. */
  openCareLevels(): void {
    this.openingCare = true;
    this.catalog.listServices().subscribe({
      next: (list) => {
        this.openingCare = false;
        const svc = list.find((x) => x.careLevelsEnabled);
        if (svc) this.router.navigate(['/catalog/services', svc.id, 'care-levels']);
        else this.router.navigate(['/catalog']);
      },
      error: () => { this.openingCare = false; this.router.navigate(['/catalog']); },
    });
  }
}

