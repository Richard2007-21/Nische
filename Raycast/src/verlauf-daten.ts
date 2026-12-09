import { readFileSync } from "fs";
import { homedir } from "os";
import { join } from "path";

/** Ein Diktat aus Nische (`~/Library/Application Support/Nische/Diktat/verlauf.json`). */
export interface Diktat {
  id: string;
  text: string;
  /** Sekunden */
  dauer: number;
  modell: string;
  zeit: Date;
}

export const verlaufDatei = join(homedir(), "Library/Application Support/Nische/Diktat/verlauf.json");

/** Swift speichert Zeiten als Sekunden seit dem 1. 1. 2001 */
const swiftNull = 978307200;

export function verlaufLesen(): Diktat[] {
  try {
    const roh = JSON.parse(readFileSync(verlaufDatei, "utf8")) as Array<{
      id: string;
      text: string;
      dauer: number;
      modell: string;
      zeit: number;
    }>;
    return roh.map((e) => ({ ...e, zeit: new Date((e.zeit + swiftNull) * 1000) }));
  } catch {
    return [];
  }
}

export function dauerText(sekunden: number): string {
  const s = Math.round(sekunden);
  return s < 60 ? `${s} s` : `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")} min`;
}
