import { Component } from '@angular/core';
import { RouterOutlet } from '@angular/router';
import { PwaUpdateBarComponent } from './core/pwa-update-bar.component';
import { ThemeService } from './core/theme.service';

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [RouterOutlet, PwaUpdateBarComponent],
  templateUrl: './app.component.html',
  styleUrl: './app.component.scss'
})
export class AppComponent {
  title = 'pezvo_admin';
  // Created at start-up so the theme applies on every page, login included.
  constructor(_theme: ThemeService) {}
}
