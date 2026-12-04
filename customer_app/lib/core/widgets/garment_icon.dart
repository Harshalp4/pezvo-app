import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_color_scheme.dart';

/// Pezvo's own garment line icons (24×24, 1.6 stroke, round caps) so every
/// item has a recognisable picture instead of a letter or a generic hanger.
/// `C` is replaced with the colour; dots use `fill="C"`.
const Map<String, String> _paths = {
  'shirt':
      '<path d="M9 3 4.5 5.5 6 10l2-1v12h8V9l2 1 1.5-4.5L15 3"/><path d="M9 3l3 4 3-4"/><path d="M12 7v14"/><circle cx="12" cy="11" r=".8" fill="C" stroke="none"/><circle cx="12" cy="15" r=".8" fill="C" stroke="none"/>',
  'tshirt':
      '<path d="M8.5 3.5 3.5 6.5l2 4 2-1v11h9v-11l2 1 2-4-5-3c-.5 1.5-1.8 2.5-3.5 2.5S9 5 8.5 3.5Z"/>',
  'pant': '<path d="M7 3h10l1.5 18h-5L12 9l-1.5 12h-5Z"/><path d="M7 6h10"/>',
  'jeans':
      '<path d="M7 3h10l1.5 18h-5L12 9l-1.5 12h-5Z"/><path d="M7 6h10"/><path d="M8.6 6c.3 1.4-.2 2.3-1.4 2.6"/><path d="M15.4 6c-.3 1.4.2 2.3 1.4 2.6"/><path d="M12 6v3"/>',
  'blazer':
      '<path d="M8 3 4 5.5V21h16V5.5L16 3"/><path d="M8 3l2 7 2 3 2-3 2-7"/><path d="M12 13v8"/><circle cx="12" cy="16.5" r=".8" fill="C" stroke="none"/><path d="M6.5 15.5H9"/>',
  'suit':
      '<path d="M8 3 4 5.5V21h16V5.5L16 3"/><path d="M8 3l3 9M16 3l-3 9"/><path d="M11.2 5.5h1.6l-.3 1.5h-1Z"/><path d="M11.5 7 11 12.5l1 1.5 1-1.5L12.5 7"/>',
  'jacket':
      '<path d="M8 3.5 4 6l.5 7H6v7.5h12V13h1.5L20 6l-4-2.5"/><path d="M8 3.5c1 1.5 2.5 2 4 2s3-.5 4-2"/><path d="M12 5.5v15"/><path d="M7.5 14 9 16M16.5 14 15 16"/>',
  'saree':
      '<circle cx="12" cy="4.6" r="1.8"/><path d="M9.5 8h5L16 21H8Z"/><path d="M14.5 8 8.9 15"/><path d="M8.4 18.4h7.2"/>',
  'lehenga':
      '<circle cx="12" cy="4.6" r="1.8"/><path d="M10 8h4l-.7 4h-2.6Z"/><path d="M10.7 12 6 20.5c4 1.4 8 1.4 12 0L13.3 12"/><path d="M8.8 16.5c2.1.8 4.3.8 6.4 0"/>',
  'blouse':
      '<path d="M8 4 4.5 6.5 6 9.5 7.5 9 7 19h10l-.5-10 1.5.5 1.5-3L16 4c-1 2-2.5 3-4 3S9 6 8 4Z"/><path d="M7.2 15h9.6"/>',
  'kurta':
      '<path d="M9 3 5 5l1 6 1.5-.5V21h9V10.5L18 11l1-6-4-2"/><path d="M9 3h6"/><path d="M12 3v7"/><circle cx="12" cy="6" r=".7" fill="C" stroke="none"/><circle cx="12" cy="8.5" r=".7" fill="C" stroke="none"/><path d="M7.5 18h9"/>',
  'sherwani':
      '<path d="M8.5 3h7L19 5v16H5V5Z"/><path d="M10 3v2h4V3"/><path d="M12 5v16"/><circle cx="12" cy="8.5" r=".8" fill="C" stroke="none"/><circle cx="12" cy="12" r=".8" fill="C" stroke="none"/><circle cx="12" cy="15.5" r=".8" fill="C" stroke="none"/>',
  'sweater':
      '<path d="M8.5 3.5 4.5 5.5 3 18h3l1-8v10.5h10V10l1 8h3L19.5 5.5l-4-2c-.5 1.5-1.8 2.5-3.5 2.5S9 5 8.5 3.5Z"/><path d="M7 18h10"/><path d="m8.5 12 1.75 1.5L12 12l1.75 1.5L15.5 12"/>',
  'tie':
      '<path d="M10 3h4l-1 3h-2Z"/><path d="M11 6 9.5 17l2.5 4 2.5-4L13 6"/>',
  'kids':
      '<path d="M9 3 5 5.5 6.5 9 8 8.3V14l1 6h2l1-4 1 4h2l1-6V8.3l1.5.7L19 5.5 15 3c-.5 1.5-1.7 2.3-3 2.3S9.5 4.5 9 3Z"/><circle cx="12" cy="9" r=".7" fill="C" stroke="none"/><circle cx="12" cy="12" r=".7" fill="C" stroke="none"/>',
  'silk':
      '<path d="M3 9c3-2.5 6-2.5 9 0s6 2.5 9 0v9c-3 2.5-6 2.5-9 0s-6-2.5-9 0Z"/><path d="M18 2.5v3M16.5 4h3"/>',
  'bed':
      '<path d="M3 5v14M21 13v6"/><path d="M3 15h18M3 13h18"/><rect x="5" y="9" width="5" height="4" rx="1.5"/><path d="M11 13l2-3h8v3"/>',
  'blanket':
      '<rect x="3" y="4.5" width="18" height="4.5" rx="2"/><rect x="3" y="10" width="18" height="4.5" rx="2"/><rect x="3" y="15.5" width="18" height="4.5" rx="2"/>',
  'pillow':
      '<path d="M5 6c4.7-1.7 9.3-1.7 14 0 1.7 4 1.7 8 0 12-4.7 1.7-9.3 1.7-14 0-1.7-4-1.7-8 0-12Z"/><path d="M8.5 9.5c2.3-.6 4.7-.6 7 0"/>',
  'curtain':
      '<path d="M3 4h18"/><path d="M5 4v16h4c-1-4.5-.5-10 1.5-16"/><path d="M19 4v16h-4c1-4.5.5-10-1.5-16"/>',
  'towel':
      '<path d="M4 5h16"/><path d="M6 5v14a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V5"/><path d="M6 15h12"/><path d="M9.5 5v7"/>',
  'carpet':
      '<rect x="3" y="7" width="18" height="10" rx="1"/><rect x="5.5" y="9.5" width="13" height="5"/><path d="M6 7V5M9 7V5M12 7V5M15 7V5M18 7V5M6 17v2M9 17v2M12 17v2M15 17v2M18 17v2"/>',
  'sofa':
      '<path d="M5 10.5V8a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v2.5"/><path d="M3 12a1.5 1.5 0 0 1 3 0v2h12v-2a1.5 1.5 0 0 1 3 0v5H3Z"/><path d="M5 17v2M19 17v2"/>',
  'cushion':
      '<rect x="4" y="4" width="16" height="16" rx="4"/><circle cx="9" cy="9" r=".8" fill="C" stroke="none"/><circle cx="15" cy="9" r=".8" fill="C" stroke="none"/><circle cx="9" cy="15" r=".8" fill="C" stroke="none"/><circle cx="15" cy="15" r=".8" fill="C" stroke="none"/><circle cx="12" cy="12" r=".8" fill="C" stroke="none"/>',
  'shoe':
      '<path d="M3 16v-5l4-2 2.5 2c1.7.7 3.5.9 5.5.5l4 1.5c1.3.5 2 1.6 2 3Z"/><path d="M3 16v2h18v-2"/><path d="m8 11.5 1-1M10.2 12.3l1-1"/>',
  'boot':
      '<path d="M7 3h6v9l6 2.5c1.3.6 2 1.6 2 3V19H7Z"/><path d="M7 16.5h14"/><path d="M7 6h6"/>',
  'heel':
      '<path d="M4 13c2-2 4-2.3 6 0 2 2.3 4.5 3 8 3 1.5.1 2.5 1 2.5 2.5H9.5C8 17 7 16.3 6 16l-.5 4.5h-1Z"/>',
  'sandal':
      '<path d="M10 3c3.5 0 4.7 4 4.5 8l-.5 7c-.2 2.5-1.5 3-3 3s-2.8-.7-2.8-3l-.4-8C7.5 6 8 3 10 3Z"/><path d="m7.9 8 6.9 1M8.1 13l6.3 1"/>',
  'handbag':
      '<path d="M5 9h14l-1 11H6Z"/><path d="M9 9V7a3 3 0 0 1 6 0v2"/><path d="M11 12.5h2"/>',
  'backpack':
      '<path d="M6 9a6 4 0 0 1 12 0v11H6Z"/><path d="M10 5V3.5h4V5"/><path d="M6 10.5h12"/><rect x="8.5" y="14" width="7" height="4" rx="1"/>',
  'wallet':
      '<path d="M4 7h14a2 2 0 0 1 2 2v9a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1Z"/><path d="m4 7 11-3 1 3"/><rect x="15" y="11.5" width="5" height="3" rx="1"/>',
  'teddy':
      '<circle cx="8" cy="5" r="1.8"/><circle cx="16" cy="5" r="1.8"/><circle cx="12" cy="9" r="4.5"/><circle cx="12" cy="10.6" r="1.3"/><circle cx="10.3" cy="8" r=".6" fill="C" stroke="none"/><circle cx="13.7" cy="8" r=".6" fill="C" stroke="none"/><path d="M8.5 13c-2.5 3-1.5 6.5-1.5 6.5h10s1-3.5-1.5-6.5"/>',
};

/// Icon key for an item name ("Silk Saree", "Pant / Jeans", "Shoes Wash"…).
/// Order matters: the more specific words are checked first.
String? garmentIconKey(String name) {
  final n = name.toLowerCase();
  bool has(List<String> w) => w.any(n.contains);
  if (has(['t-shirt', 'tshirt', 't shirt'])) return 'tshirt';
  if (has(['sweater', 'woolen', 'woollen', 'cardigan', 'hoodie'])) {
    return 'sweater';
  }
  if (has(['leather jacket', 'jacket', 'coat'])) return 'jacket';
  if (has(['sherwani'])) return 'sherwani';
  if (has(['lehenga', 'gown', 'anarkali', 'dress'])) return 'lehenga';
  if (has(['saree', 'sari'])) return 'saree';
  if (has(['blouse', 'top'])) return 'blouse';
  if (has(['kurta', 'kurti'])) return 'kurta';
  if (has(['suit'])) return 'suit';
  if (has(['blazer'])) return 'blazer';
  if (has(['shirt'])) return 'shirt';
  if (has(['jeans'])) return n.contains('pant') ? 'pant' : 'jeans';
  if (has(['pant', 'trouser', 'chino'])) return 'pant';
  if (has(['tie'])) return 'tie';
  if (has(['kid', 'baby'])) return 'kids';
  if (has(['silk', 'delicate', 'chiffon'])) return 'silk';
  if (has(['bedsheet', 'bed sheet', 'bed'])) return 'bed';
  if (has(['blanket', 'quilt', 'duvet', 'comforter', 'razai'])) {
    return 'blanket';
  }
  if (has(['pillow', 'cushion cover'])) return 'pillow';
  if (has(['curtain', 'drape'])) return 'curtain';
  if (has(['towel', 'napkin'])) return 'towel';
  if (has(['carpet', 'rug', 'mat'])) return 'carpet';
  if (has(['sofa', 'couch'])) return 'sofa';
  if (has(['panel', 'cushion'])) return 'cushion';
  if (has(['boot'])) return 'boot';
  if (has(['heel'])) return 'heel';
  if (has(['sandal', 'kolhapuri', 'chappal', 'slipper'])) return 'sandal';
  if (has(['shoe', 'sneaker', 'loafer'])) return 'shoe';
  if (has(['handbag', 'purse', 'clutch'])) return 'handbag';
  if (has(['backpack', 'bag'])) return 'backpack';
  if (has(['wallet', 'belt'])) return 'wallet';
  if (has(['toy', 'teddy', 'plush'])) return 'teddy';
  return null;
}

/// SVG markup for [key] drawn in [color].
String garmentSvg(String key, Color color) {
  final hex =
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  final body = (_paths[key] ?? '').replaceAll('"C"', '"$hex"');
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
      'fill="none" stroke="$hex" stroke-width="1.6" stroke-linecap="round" '
      'stroke-linejoin="round">$body</svg>';
}

/// Kept for callers that only need a Material icon.
IconData? garmentIconFor(String name) =>
    garmentIconKey(name) == null ? null : Icons.checkroom_outlined;

class GarmentIcon extends StatelessWidget {
  const GarmentIcon({super.key, required this.name, this.size = 42});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final key = garmentIconKey(name);
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.primary.withValues(alpha: .10),
        border: Border.all(color: c.primary.withValues(alpha: .18)),
      ),
      child:
          key != null
              ? SvgPicture.string(
                garmentSvg(key, c.primary),
                width: size * .58,
                height: size * .58,
                excludeFromSemantics: true,
              )
              : Text(
                initial,
                style: TextStyle(
                  fontSize: size * .42,
                  fontWeight: FontWeight.w700,
                  color: c.primary,
                ),
              ),
    );
  }
}
