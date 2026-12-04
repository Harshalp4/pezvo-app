import type { MetadataRoute } from 'next';

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: 'PEZVO Execution Control Center',
    short_name: 'PEZVO ECC',
    description:
      'Where PEZVO stands today, what is pending, who owns it and what is blocking us.',
    start_url: '/',
    scope: '/',
    display: 'standalone',
    orientation: 'portrait-primary',
    background_color: '#f7f5ef',
    theme_color: '#022a33',
    categories: ['business', 'productivity'],
    icons: [
      { src: '/icons/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/icons/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/icons/maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
    ],
    shortcuts: [
      { name: 'What needs attention', url: '/' },
      { name: 'All tasks', url: '/tasks' },
    ],
  };
}
