import { Component } from '@angular/core';
import { RouterOutlet } from '@angular/router';
import { PwaUpdateBarComponent } from './core/pwa-update-bar.component';

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [RouterOutlet, PwaUpdateBarComponent],
  templateUrl: './app.component.html',
  styleUrl: './app.component.scss'
})
export class AppComponent {
  title = 'pezvo_admin';
}
