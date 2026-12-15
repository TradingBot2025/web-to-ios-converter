import { useState } from 'react';

export default function Home() {
  const [url, setUrl] = useState('');
  const [status, setStatus] = useState('');

  const buildApp = async () => {
    setStatus('Initiating build...');
    try {
      const res = await fetch('/api/build', {
        method: 'POST',
        body: JSON.stringify({ url }),
      });
      const data = await res.json();
      setStatus(data.message);
    } catch (e) {
      setStatus('Error building app.');
    }
  };

  return (
    <div style={{ padding: '50px', fontFamily: 'sans-serif' }}>
      <h1>Web to iOS Converter</h1>
      <input 
        value={url} 
        onChange={(e) => setUrl(e.target.value)} 
        placeholder="Enter website URL"
        style={{ width: '300px', padding: '10px' }}
      />
      <button onClick={buildApp} style={{ padding: '10px 20px', marginLeft: '10px' }}>
        Build iOS App
      </button>
      <p>{status}</p>
    </div>
  );
}
