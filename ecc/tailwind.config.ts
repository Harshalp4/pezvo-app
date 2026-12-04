import type { Config } from 'tailwindcss';

export default {
  content: ['./src/**/*.{ts,tsx}'],
  theme: {
    extend: {
      colors: {
        navy: {
          // Pezvo teal scale (key kept as `navy` so existing classes keep working)
          50: '#f7f5ef', 100: '#e8f1f2', 200: '#c9dfe2', 300: '#9cc3c9',
          400: '#5a7479', 500: '#4a6469', 600: '#2f5a63', 700: '#0a5c6e',
          800: '#044f60', 900: '#033b48', 950: '#022a33',
        },
        aqua: { 400: '#4fc5d0', 500: '#29b6c4', 600: '#1e9aa8' },
        gold: {
          300: '#e9cf9f', 400: '#dbb376', 500: '#d4a35b', 600: '#b3843f',
        },
      },
      fontFamily: {
        sans: ['Rubik', 'ui-sans-serif', 'system-ui', '-apple-system', 'Segoe UI', 'sans-serif'],
      },
    },
  },
  plugins: [],
} satisfies Config;
