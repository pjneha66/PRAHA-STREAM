import 'package:material_ui/material_ui.dart';

import 'screens/details_screen.dart';
import 'theme/praha_theme.dart';
import 'models/media_item.dart';

/// The app's one page transition: a soft fade, lift and settle. Honors reduced
/// motion by returning the page untouched.
Route<T> prahaRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final reduce = (MediaQuery.maybeOf(context)?.disableAnimations ?? false) || PrahaMotion.reduceMotion;
      if (reduce) return child;
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.045), end: Offset.zero).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

/// Opens the details screen for [item] with its shared poster transition.
Future<void> openDetails(BuildContext context, MediaItem item) {
  return Navigator.of(context).push(prahaRoute(DetailsScreen(initial: item)));
}
