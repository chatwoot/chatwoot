import { convertAudio } from '../audioConversionUtils';

const SAMPLE_RATE = 44100;
const MP3_FRAME_SYNC = 0xff;

const readBytes = blob =>
  new Promise(resolve => {
    const reader = new FileReader();
    reader.onload = () => resolve(new Uint8Array(reader.result));
    reader.readAsArrayBuffer(blob);
  });

const stubDecodedAudio = decodeAudioData => {
  vi.stubGlobal(
    'AudioContext',
    class {
      decodeAudioData = decodeAudioData;
    }
  );
};

describe('convertAudio', () => {
  const recording = {
    type: 'audio/webm',
    arrayBuffer: async () => new ArrayBuffer(8),
  };

  afterEach(() => vi.unstubAllGlobals());

  it('encodes a recording to MP3', async () => {
    const samples = Float32Array.from({ length: SAMPLE_RATE }, (_, index) =>
      Math.sin(index / 10)
    );
    stubDecodedAudio(async () => ({
      length: samples.length,
      numberOfChannels: 1,
      sampleRate: SAMPLE_RATE,
      getChannelData: () => samples,
    }));

    const mp3 = await convertAudio(recording, 'audio/mp3');
    const [firstByte] = await readBytes(mp3);

    expect(mp3.type).toBe('audio/mp3');
    expect(firstByte).toBe(MP3_FRAME_SYNC);
  });

  it('reports a recording that cannot be decoded', async () => {
    stubDecodedAudio(async () => {
      throw new Error('Unable to decode audio data');
    });

    await expect(convertAudio(recording, 'audio/mp3')).rejects.toThrow(
      'Conversion to MP3 failed.'
    );
  });
});
