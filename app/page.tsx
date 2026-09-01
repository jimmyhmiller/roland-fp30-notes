'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Bluetooth, CircleHelp, Music2, Play, RotateCcw } from 'lucide-react';
import { Button } from '@/components/ui/button';

const NOTE_NAMES = ['C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'A♯', 'B'];
const BLACK_NOTES = new Set([1, 3, 6, 8, 10]);
type PlayedNote = { midi: number; velocity: number };
type MidiState = 'idle' | 'connecting' | 'connected' | 'unsupported' | 'error';

function noteName(midi: number) { return `${NOTE_NAMES[midi % 12]}${Math.floor(midi / 12) - 1}`; }
function noteLabel(midi: number) { return NOTE_NAMES[midi % 12]; }

export default function Home() {
  const [midiState, setMidiState] = useState<MidiState>('idle');
  const [deviceName, setDeviceName] = useState('');
  const [activeNotes, setActiveNotes] = useState<Map<number, PlayedNote>>(new Map());
  const [recentNotes, setRecentNotes] = useState<number[]>([]);
  const [message, setMessage] = useState('Pair your piano, then connect.');
  const accessRef = useRef<MIDIAccess | null>(null);

  const handleMidiMessage = useCallback((event: MIDIMessageEvent) => {
    const [status = 0, note = 0, velocity = 0] = event.data;
    const command = status & 0xf0;
    const isOn = command === 0x90 && velocity > 0;
    const isOff = command === 0x80 || (command === 0x90 && velocity === 0);
    if (!isOn && !isOff) return;
    setActiveNotes((current) => {
      const next = new Map(current);
      if (isOn) next.set(note, { midi: note, velocity });
      if (isOff) next.delete(note);
      return next;
    });
    if (isOn) setRecentNotes((current) => [note, ...current].slice(0, 8));
  }, []);

  const attachInputs = useCallback((access: MIDIAccess) => {
    const inputs = Array.from(access.inputs.values());
    inputs.forEach((input) => { input.onmidimessage = handleMidiMessage; });
    const roland = inputs.find((input) => /roland|fp[- ]?30/i.test(input.name ?? ''));
    const chosen = roland ?? inputs[0];
    if (chosen) {
      setDeviceName(chosen.name ?? 'MIDI keyboard');
      setMidiState('connected');
      setMessage('Play a note on your FP-30.');
    } else {
      setDeviceName('');
      setMidiState('idle');
      setMessage('No MIDI input found. Pair the FP-30, then try again.');
    }
  }, [handleMidiMessage]);

  const connect = async () => {
    if (!navigator.requestMIDIAccess) {
      setMidiState('unsupported');
      setMessage('Web MIDI needs Chrome or Edge on a computer.');
      return;
    }
    try {
      setMidiState('connecting');
      setMessage('Waiting for MIDI permission…');
      const access = await navigator.requestMIDIAccess({ sysex: false });
      accessRef.current = access;
      attachInputs(access);
      access.onstatechange = () => attachInputs(access);
    } catch {
      setMidiState('error');
      setMessage('MIDI access was blocked. Allow it in your browser and retry.');
    }
  };

  useEffect(() => () => { accessRef.current?.inputs.forEach((input) => { input.onmidimessage = null; }); }, []);
  const sortedNotes = useMemo(() => Array.from(activeNotes.values()).sort((a, b) => a.midi - b.midi), [activeNotes]);
  const demoNote = () => {
    const note = [60, 64, 67, 72][Math.floor(Math.random() * 4)];
    setActiveNotes(new Map([[note, { midi: note, velocity: 92 }]]));
    setRecentNotes((current) => [note, ...current].slice(0, 8));
    setMessage('Demo note — connect your FP-30 when ready.');
    window.setTimeout(() => setActiveNotes(new Map()), 650);
  };

  return (
    <main className="min-h-screen px-4 py-5 sm:px-8 sm:py-8">
      <div className="mx-auto flex min-h-[calc(100vh-2.5rem)] max-w-6xl flex-col">
        <header className="flex items-center justify-between gap-4">
          <div className="flex items-center gap-3">
            <div className="grid size-10 place-items-center rounded-xl bg-[var(--ink)] text-[var(--paper)] shadow-sm"><Music2 className="size-5" /></div>
            <div><p className="text-lg font-semibold tracking-[-0.03em]">Keylight</p><p className="text-xs text-[var(--muted-copy)]">for Roland FP-30</p></div>
          </div>
          <div className={`status-pill ${midiState === 'connected' ? 'is-connected' : ''}`}><span className="status-dot" />{midiState === 'connected' ? deviceName : 'Not connected'}</div>
        </header>

        <section className="flex flex-1 flex-col items-center justify-center py-10 text-center">
          <p className="mb-5 text-xs font-semibold uppercase tracking-[0.2em] text-[var(--muted-copy)]">Now playing</p>
          <div aria-live="polite" className="min-h-[9rem] sm:min-h-[12rem]">
            {sortedNotes.length ? <div className="flex flex-wrap items-baseline justify-center gap-x-5 gap-y-2">
              {sortedNotes.map(({ midi, velocity }) => <div key={midi} className="note-pop" style={{ '--velocity': velocity / 127 } as React.CSSProperties}><span className="note-letter">{noteLabel(midi)}</span><span className="note-octave">{Math.floor(midi / 12) - 1}</span></div>)}
            </div> : <div className="empty-note">—</div>}
          </div>
          <p className="mt-4 max-w-lg text-sm text-[var(--muted-copy)]">{message}</p>
          <div className="mt-7 flex flex-wrap justify-center gap-3">
            <Button onClick={connect} disabled={midiState === 'connecting'} size="lg" className="rounded-full bg-[var(--accent)] px-6 text-white hover:bg-[var(--accent-dark)]"><Bluetooth className="size-4" />{midiState === 'connecting' ? 'Connecting…' : midiState === 'connected' ? 'Refresh MIDI' : 'Connect piano'}</Button>
            <Button onClick={demoNote} variant="outline" size="lg" className="rounded-full border-[var(--line)] bg-white/60 px-5"><Play className="size-4" /> Try demo</Button>
          </div>
        </section>

        <section className="keyboard-card" aria-label="Piano keyboard showing active notes">
          <div className="mb-4 flex items-center justify-between gap-4 px-1">
            <div className="text-left"><p className="text-xs font-semibold uppercase tracking-[0.16em] text-[var(--muted-copy)]">Keyboard</p><p className="mt-1 text-sm">C2–C7</p></div>
            <button onClick={() => setRecentNotes([])} className="history-clear" disabled={!recentNotes.length}><RotateCcw className="size-3.5" /> Clear history</button>
          </div>
          <PianoKeyboard active={new Set(activeNotes.keys())} />
          <div className="mt-5 flex min-h-8 items-center gap-2 overflow-hidden">
            <span className="mr-1 whitespace-nowrap text-xs text-[var(--muted-copy)]">Recent</span>
            {recentNotes.length ? recentNotes.map((note, index) => <span key={`${note}-${index}`} className="recent-chip">{noteName(note)}</span>) : <span className="text-sm text-[var(--muted-copy)]">Your notes will appear here</span>}
          </div>
        </section>
        <footer className="mt-5 flex items-center justify-center gap-2 text-center text-xs text-[var(--muted-copy)]"><CircleHelp className="size-3.5 shrink-0" /> Pair the FP-30 in Bluetooth MIDI settings first. Use Chrome or Edge.</footer>
      </div>
    </main>
  );
}

function PianoKeyboard({ active }: { active: Set<number> }) {
  const notes = Array.from({ length: 61 }, (_, index) => index + 36);
  const whiteNotes = notes.filter((note) => !BLACK_NOTES.has(note % 12));
  return <div className="piano" role="img" aria-label={active.size ? `Playing ${Array.from(active).map(noteName).join(', ')}` : 'No notes playing'}>
    {whiteNotes.map((note) => <div key={note} className={`white-key ${active.has(note) ? 'active' : ''}`}>
      {note % 12 === 0 && <span>{noteName(note)}</span>}
      {notes.includes(note + 1) && BLACK_NOTES.has((note + 1) % 12) && <div className={`black-key ${active.has(note + 1) ? 'active' : ''}`} />}
    </div>)}
  </div>;
}
