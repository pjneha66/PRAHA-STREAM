// The bundled engines only ask Capacitor which platform they are running on.
export const Capacitor = {
  getPlatform: () => 'android',
  isNativePlatform: () => true,
  isPluginAvailable: () => false,
  Plugins: {},
};
export default Capacitor;
