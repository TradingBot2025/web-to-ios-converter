import { useState } from 'react';

export default function Home() {
  const [url, setUrl] = useState('');
  const [status, setStatus] = useState('');

  const buildApp = async () => {
    setStatus('Initiating build...');
    try {
      const res = await fetch('/api/build', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ url }),
      });
      const data = await res.json();
      setStatus(data.message + (data.downloadLink ? ` Download: ${data.downloadLink}` : ''));
    } catch (e) {
      setStatus('Error building app.');
    }
  };

  return (
    <div style={{ padding: '50px', fontFamily: 'sans-serif', maxWidth: '600px', margin: '0 auto' }}>
      <h1>Web to iOS Converter</h1>
      <p>Enter your website URL to generate an iOS build.</p>
      <input 
        value={url} 
        onChange={(e) => setUrl(e.target.value)} 
        placeholder="https://example.com"
        style={{ width: '100%', padding: '12px', marginBottom: '10px' }}
      />
      <button onClick={buildApp} style={{ padding: '10px 20px', cursor: 'pointer', backgroundColor: '#0070f3', color: 'white', border: 'none', borderRadius: '5px' }}>
        Generate & Build iOS App
      </button>
      <div style={{ marginTop: '20px', padding: '15px', background: '#f4f4f4', borderRadius: '5px' }}>
        <strong>Status:</strong> {status}
      </div>
    </div>
  );
}
