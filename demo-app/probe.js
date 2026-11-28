// Throwaway probe for testing the cleanup → retire path. Not part of the demo.
async function probeLabel(getFlag, uid) {
  const v = await getFlag(uid, 'retire_probe');
  if (v === 'probe-on') {
    return 'probe on';
  } else {
    return 'probe off';
  }
}
module.exports = { probeLabel };
