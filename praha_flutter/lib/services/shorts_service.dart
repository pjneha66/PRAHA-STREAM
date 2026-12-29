import '../models/addon.dart';

/// The VyseTV example addon: static catalogs of public-domain films and silent
/// shorts in a public repository (the same one the React app offers).
const String shortsAddonUrl =
    'https://gitlab.com/ayman707-ux/vyse-extensions/-/raw/main/examples/stremio-static/manifest.json';

final RegExp _shortsMarker = RegExp('short', caseSensitive: false);

/// A catalog is shorts when it declares the type `shorts` (VyseTV's plugin
/// contract) or when its id or name says "short" (the Stremio fallback).
bool isShortsCatalog({required String type, required String id, required String name}) {
  if (type.toLowerCase() == 'shorts') return true;
  return _shortsMarker.hasMatch(id) || _shortsMarker.hasMatch(name);
}

class ShortsRow {
  final Addon addon;
  final AddonCatalog catalog;
  final String title;

  const ShortsRow({required this.addon, required this.catalog, required this.title});
}

/// Every shorts catalog among the installed addons, in install order, each
/// catalog once (the key is the catalog's id within its addon — never the
/// type, so a catalog cannot list twice under two types).
List<ShortsRow> shortsCatalogs(List<Addon> addons) {
  final out = <ShortsRow>[];
  final seen = <String>{};
  for (final addon in addons) {
    if (!addon.enabled || !addon.resources.contains('catalog')) continue;
    for (final catalog in addon.catalogDefs) {
      if (!isShortsCatalog(type: catalog.type, id: catalog.id, name: catalog.name)) continue;
      final key = '${addon.manifestUrl}:${catalog.id}';
      if (!seen.add(key)) continue;
      out.add(ShortsRow(
        addon: addon,
        catalog: catalog,
        title: catalog.name.isNotEmpty ? catalog.name : '${addon.name} shorts',
      ));
    }
  }
  return out;
}
