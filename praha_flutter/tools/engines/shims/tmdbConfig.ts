// The sandbox substitutes __PRAHA_TMDB__ with the app's effective TMDB key in
// every outgoing request (see JsSandbox._restoreTmdb).
export function getTmdbApiKey(): string {
  return '__PRAHA_TMDB__';
}
