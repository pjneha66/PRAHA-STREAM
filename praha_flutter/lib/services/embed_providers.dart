/// Port of services/embedProviders.ts: the embed iframe presets and templates.
class EmbedProvider {
  final String id;
  final String name;
  final String movie;
  final String series;

  const EmbedProvider({required this.id, required this.name, required this.movie, required this.series});
}

const List<EmbedProvider> embedPresets = [
  EmbedProvider(id: 'movienight', name: 'MovieNight (4K HLS)', movie: 'https://movienig.ht/watch/movie/{tmdb}', series: 'https://movienig.ht/watch/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'videasy', name: 'Videasy (Multi-CDN)', movie: 'https://player.videasy.to/movie/{tmdb}', series: 'https://player.videasy.to/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vidlink', name: 'VidLink', movie: 'https://vidlink.pro/movie/{tmdb}', series: 'https://vidlink.pro/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vixsrc', name: 'VixSrc', movie: 'https://vixsrc.to/movie/{id}', series: 'https://vixsrc.to/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'vidcore', name: 'VidCore', movie: 'https://vidcore.org/embed/movie/{tmdb}', series: 'https://vidcore.org/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vidfast', name: 'VidFast', movie: 'https://vidfast.vc/movie/{id}', series: 'https://vidfast.vc/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'flystream', name: 'FlyStream (4K HEVC)', movie: 'https://flystream.net/embed/movie/{tmdb}', series: 'https://flystream.net/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'multiembed', name: 'MultiEmbed (2embed)', movie: 'https://www.2embed.cc/embed/{tmdb}', series: 'https://www.2embed.cc/embedtv/{tmdb}&s={season}&e={episode}'),
  EmbedProvider(id: 'vidsrc-me', name: 'VidSrc Me', movie: 'https://vidsrc.me/embed/movie/{tmdb}', series: 'https://vidsrc.me/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'xdownloader', name: 'XDownloader (Films365)', movie: 'https://www.films365.org/embed/movie/{tmdb}', series: 'https://www.films365.org/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vidrock', name: 'VidRock', movie: 'https://vidrock.net/movie/{id}', series: 'https://vidrock.net/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'vidsrc-sh', name: 'VidSrc.sh', movie: 'https://vidsrc.sh/embed/movie/{id}', series: 'https://vidsrc.sh/embed/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'vidsrc-to', name: 'VidSrc.to', movie: 'https://vidsrc.to/embed/movie/{id}', series: 'https://vidsrc.to/embed/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'vidnest', name: 'VidNest', movie: 'https://vidnest.fun/movie/{tmdb}', series: 'https://vidnest.fun/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vidzee', name: 'VidZee', movie: 'https://player.vidzee.wtf/embed/movie/{tmdb}', series: 'https://player.vidzee.wtf/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'vidapi', name: 'VidAPI', movie: 'https://vaplayer.ru/embed/movie/{id}', series: 'https://vaplayer.ru/embed/tv/{id}/{season}/{episode}'),
  EmbedProvider(id: 'primesrc', name: 'PrimeSrc', movie: 'https://primesrc.me/embed/movie?tmdb={tmdb}', series: 'https://primesrc.me/embed/tv?tmdb={tmdb}&season={season}&episode={episode}'),
  EmbedProvider(id: 'cinemaos', name: 'CinemaOS', movie: 'https://cinemaos.tech/player/{tmdb}', series: 'https://cinemaos.tech/player/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'cinextream', name: 'Cinextream', movie: 'https://cinextream.cc/api/embed/movie/{tmdb}', series: 'https://cinextream.cc/api/embed/tv/{tmdb}/{season}/{episode}'),
  EmbedProvider(id: 'superembed', name: 'SuperEmbed', movie: 'https://multiembed.mov/?video_id={tmdb}&tmdb=1', series: 'https://multiembed.mov/?video_id={tmdb}&tmdb=1&s={season}&e={episode}'),
];

final RegExp _knownPlaceholder = RegExp(r'^\{(?:id|tmdb|imdb|season|episode)\}$');

/// Throws [FormatException] when a template is malformed or unsafe.
void validateEmbedTemplate(String template, String type) {
  if (template.isEmpty || template.length > 2048 || !RegExp(r'\{(?:id|tmdb|imdb)\}').hasMatch(template)) {
    throw const FormatException('Template must contain {id}, {tmdb}, or {imdb}.');
  }
  if (type == 'series' && (!template.contains('{season}') || !template.contains('{episode}'))) {
    throw const FormatException('Series template must include {season} and {episode}.');
  }
  for (final match in RegExp(r'\{[^}]*\}').allMatches(template)) {
    if (!_knownPlaceholder.hasMatch(match.group(0)!)) {
      throw const FormatException('Unknown template placeholder.');
    }
  }
  final authority = RegExp(r'^https://([^/?#]+)', caseSensitive: false).firstMatch(template)?.group(1);
  if (authority == null || authority.isEmpty || RegExp(r'[{}@]').hasMatch(authority)) {
    throw const FormatException('Use an HTTPS URL with a fixed host and no credentials.');
  }
  final uri = Uri.tryParse(template.replaceAll(RegExp(r'\{(?:id|tmdb|imdb|season|episode)\}'), '1'));
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
    throw const FormatException('Only HTTPS templates without credentials are allowed.');
  }
}

String buildEmbedUrl(
  EmbedProvider provider, {
  required bool isSeries,
  String? tmdbId,
  String? imdbId,
  int season = 1,
  int episode = 1,
}) {
  final template = isSeries ? provider.series : provider.movie;
  validateEmbedTemplate(template, isSeries ? 'series' : 'movie');
  final tmdb = (tmdbId ?? '').trim();
  final imdb = (imdbId ?? '').trim();
  final hasTmdb = RegExp(r'^\d+$').hasMatch(tmdb);
  final hasImdb = RegExp(r'^tt\d+$').hasMatch(imdb);
  if ((template.contains('{tmdb}') && !hasTmdb) ||
      (template.contains('{imdb}') && !hasImdb) ||
      (template.contains('{id}') && !hasTmdb && !hasImdb)) {
    throw const FormatException('The required TMDB or IMDb ID is unavailable for this title.');
  }
  if (season < 1 || episode < 1) {
    throw const FormatException('Season and episode must be positive numbers.');
  }
  final values = <String, String>{
    'id': hasTmdb ? tmdb : imdb,
    'tmdb': tmdb,
    'imdb': imdb,
    'season': '$season',
    'episode': '$episode',
  };
  final result = template.replaceAllMapped(
    RegExp(r'\{(id|tmdb|imdb|season|episode)\}'),
    (match) => Uri.encodeComponent(values[match.group(1)!] ?? ''),
  );
  final uri = Uri.tryParse(result);
  if (uri == null || uri.scheme != 'https') {
    throw const FormatException('Only HTTPS providers are supported.');
  }
  return result;
}

/// Applies only user-saved valid overrides; corrupt storage never replaces a preset.
List<EmbedProvider> applyEmbedOverrides(List<EmbedProvider> presets, Map<String, dynamic>? overrides) {
  if (overrides == null) return presets;
  return presets.map((provider) {
    final value = overrides[provider.id];
    if (value is! Map) return provider;
    final movie = value['movie'];
    final series = value['series'];
    if (movie is! String || series is! String) return provider;
    try {
      validateEmbedTemplate(movie, 'movie');
      validateEmbedTemplate(series, 'series');
      return EmbedProvider(id: provider.id, name: provider.name, movie: movie, series: series);
    } catch (_) {
      return provider;
    }
  }).toList();
}
