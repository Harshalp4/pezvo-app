import { Component, inject, signal } from '@angular/core';
import { BrandLogoService } from '../../core/brand-logo.service';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { CommonModule } from '@angular/common';
import { AuthService } from '../../core/auth.service';

@Component({
  selector: 'app-login',
  standalone: true,
  imports: [CommonModule, FormsModule],
  templateUrl: './login.component.html',
  styleUrl: './login.component.scss',
})
export class LoginComponent {
  step = signal<'email' | 'otp'>('email');
  email = '';
  otp = '';
  loading = signal(false);
  error = signal<string | null>(null);
  info = signal<string | null>(null);

  readonly brandLogo = inject(BrandLogoService);

  constructor(private auth: AuthService, private router: Router) {
    this.brandLogo.load();
  }

  /** Step 1 — request a one-time code for an allowlisted admin email. */
  sendCode() {
    this.error.set(null);
    const email = this.email.trim().toLowerCase();
    if (!email || !email.includes('@')) {
      this.error.set('Enter a valid email');
      return;
    }
    this.email = email;
    this.loading.set(true);
    this.auth.sendAdminOtp(email).subscribe({
      next: () => {
        this.loading.set(false);
        this.info.set(`We sent a code to ${email}`);
        this.step.set('otp');
      },
      error: (err) => {
        this.loading.set(false);
        this.error.set(
          err?.error?.message ||
            (err?.status === 401
              ? 'This email is not authorised for admin access.'
              : 'Failed to send code')
        );
      },
    });
  }

  /** Step 2 — verify the code and start the session. */
  verify() {
    this.error.set(null);
    if (!this.otp.trim()) {
      this.error.set('Enter the code');
      return;
    }
    this.loading.set(true);
    this.auth.verifyAdminOtp(this.email.trim().toLowerCase(), this.otp.trim()).subscribe({
      next: () => {
        this.loading.set(false);
        this.router.navigate(['/dashboard']);
      },
      error: (err) => {
        this.loading.set(false);
        this.error.set(
          err?.message || err?.error?.message || 'Invalid or expired code'
        );
      },
    });
  }

  changeEmail() {
    this.step.set('email');
    this.otp = '';
    this.error.set(null);
    this.info.set(null);
  }
}
