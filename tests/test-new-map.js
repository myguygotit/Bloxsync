const http = require('http');

function post(url, data) {
  return new Promise((resolve, reject) => {
    const payload = JSON.stringify(data);
    const req = http.request(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload)
      }
    }, res => {
      let body = '';
      res.on('data', d => body += d);
      res.on('end', () => resolve(JSON.parse(body)));
    });
    req.on('error', reject);
    req.write(payload);
    req.end();
  });
}

async function run() {
  const meta = {
    placeId: 123456789012,
    placeName: 'Cyberpunk City Simulator',
    universeId: 99887766,
    placeVersion: 1
  };
  
  console.log('--- 1. Testing Handshake for NEW Map ---');
  const hs = await post('http://127.0.0.1:38888/api/handshake', meta);
  console.log('Status:', hs.status, '| isNewMap:', hs.isNewMap);
  console.log('Assigned Folder:', hs.folderPath);
  
  console.log('--- 2. Testing Batch Import for NEW Map ---');
  const imp = await post('http://127.0.0.1:38888/api/import', {
    map: meta,
    scripts: [
      {
        path: ['Workspace', 'NeonDistrict', 'TrafficSystem', 'LightController'],
        className: 'Script',
        runContext: 'Server',
        hasChildren: false,
        source: '-- Cyberpunk traffic controller\nprint("Neon traffic lights active")'
      }
    ]
  });
  console.log('Import Success:', imp.success, '| Processed:', imp.summary.totalProcessed);
}

run().catch(console.error);
