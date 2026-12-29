// Bundled engines use the vendor CryptoJS already loaded into the sandbox.
const CryptoJS = (globalThis as any).CryptoJS;
export default CryptoJS;
