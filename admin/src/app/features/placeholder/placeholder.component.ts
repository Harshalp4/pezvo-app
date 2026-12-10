import { Component, inject } from '@angular/core';
import { ActivatedRoute } from '@angular/router';

@Component({
  selector: 'app-placeholder',
  standalone: true,
  template: `
    <div class="ph">
      <h1>{{ title }}</h1>
      <p>This screen is not built yet. Coming in the next iteration.</p>
    </div>
  `,
  styles: [
    `
      .ph {
        background: var(--surface);
        border: 1px dashed rgba(var(--line-rgb), 0.2);
        border-radius: 14px;
        padding: 48px 28px;
        text-align: center;
        color: var(--text-muted);
      }
      h1 {
        margin: 0 0 8px;
        font-size: 22px;
        color: var(--text);
      }
      p {
        margin: 0;
        font-size: 13px;
      }
    `,
  ],
})
export class PlaceholderComponent {
  title = inject(ActivatedRoute).snapshot.data['title'] || 'Coming soon';
}
