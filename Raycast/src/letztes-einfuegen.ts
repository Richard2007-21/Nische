import { Clipboard, closeMainWindow, showHUD } from "@raycast/api";
import { verlaufLesen } from "./verlauf-daten";

export default async function LetztesEinfuegen() {
  const letztes = verlaufLesen()[0];
  if (!letztes) {
    await showHUD("Noch kein Diktat in Nische");
    return;
  }
  await closeMainWindow();
  await Clipboard.paste(letztes.text);
}
