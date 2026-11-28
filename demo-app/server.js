// Demo app: one page, one multivariate flag (checkout_cta), one metric event (checkout_click).
// No dependencies — Node's built-in http + fetch. Run via `make demo`.
const http = require('node:http');
const crypto = require('node:crypto');

const API = process.env.FLAGSMITH_API_URL || 'http://localhost:8000';
const ENV_KEY = process.env.FLAGSMITH_ENVIRONMENT_KEY;
const PORT = process.env.PORT || 3000;
if (!ENV_KEY) { console.error('FLAGSMITH_ENVIRONMENT_KEY missing — run `make up` first'); process.exit(1); }

const headers = { 'X-Environment-Key': ENV_KEY, 'Content-Type': 'application/json' };

// Flag value for this user; Flagsmith buckets identities into variants by weight.
async function getFlag(identifier, name) {
  const res = await fetch(`${API}/api/v1/identities/?identifier=${encodeURIComponent(identifier)}`, { headers });
  const flag = (await res.json()).flags?.find(f => f.feature.name === name);
  return flag?.enabled ? flag.feature_state_value : null;
}

function track(identifier, event, featureName) {
  return fetch(`${API}/api/v1/events/`, {
    method: 'POST', headers,
    body: JSON.stringify({ events: [{ event, identifier, feature_name: featureName, timestamp: Date.now() }] }),
  });
}

function userId(req, res) {
  const match = /(?:^|;\s*)uid=([\w-]+)/.exec(req.headers.cookie || '');
  if (match) return match[1];
  const uid = crypto.randomUUID();
  res.setHeader('Set-Cookie', `uid=${uid}; Path=/; SameSite=Lax`);
  return uid;
}

const page = (uid, button, banner) => `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>flag-janitor demo shop</title>
<style>body{font:16px system-ui;max-width:28rem;margin:4rem auto;padding:0 1rem}
button{font:inherit;padding:.75rem 1.5rem;border:0;border-radius:.5rem;cursor:pointer;background:#1f2937;color:#fff}
button.urgent{background:#b91c1c}
.banner{background:#ecfdf5;color:#065f46;padding:.5rem .75rem;border-radius:.5rem;margin:0 0 1rem}</style></head>
<body>${banner}<h1>Mechanical keyboard</h1><p>₹8,499</p>
${button}
<p id="status" role="status"></p>
<p><small>user ${uid}</small></p>
<script>
document.querySelector('button').onclick = async () => {
  const r = await fetch('/track', { method: 'POST' });
  document.getElementById('status').textContent = r.ok ? 'Event sent: checkout_click' : 'Event failed';
};
</script></body></html>`;

http.createServer(async (req, res) => {
  try {
    const uid = userId(req, res);
    if (req.method === 'POST' && req.url === '/track') {
      const [r, rBanner] = await Promise.all([
        track(uid, 'checkout_click', 'checkout_cta'),
        track(uid, 'checkout_click', 'delivery_banner'),
      ]);
      res.writeHead(r.ok && rBanner.ok ? 204 : 502).end();
      return;
    }
    if (req.url !== '/') { res.writeHead(404).end(); return; }

    const cta = await getFlag(uid, 'checkout_cta');
    let button;
    if (cta === 'urgent') {
      button = '<button class="urgent">Only 3 left — buy now</button>';
    } else {
      button = '<button>Buy now</button>';
    }
    const deliveryBanner = await getFlag(uid, 'delivery_banner');
    let banner;
    if (deliveryBanner === 'free-delivery') {
      banner = '<p class="banner" role="note">Free delivery by tomorrow</p>';
    } else {
      banner = '';
    }
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }).end(page(uid, button, banner));
  } catch (err) {
    console.error(err);
    res.writeHead(500).end('Flagsmith unreachable — is `make up` running?');
  }
}).listen(PORT, () => console.log(`Demo app on http://localhost:${PORT}`));
