// Throwaway probe for testing the cleanup → retire path. Not part of the demo.
async function probeLabel(getFlag, uid) {
  return 'probe on';
}
module.exports = { probeLabel };
