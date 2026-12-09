import { Action, ActionPanel, Icon, List } from "@raycast/api";
import { useState } from "react";
import { dauerText, Diktat, verlaufDatei, verlaufLesen } from "./verlauf-daten";

const tag = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long" });
const uhr = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit" });

function tagName(d: Date): string {
  const heute = new Date();
  const gestern = new Date();
  gestern.setDate(heute.getDate() - 1);
  if (d.toDateString() === heute.toDateString()) return "Heute";
  if (d.toDateString() === gestern.toDateString()) return "Gestern";
  return tag.format(d);
}

export default function Verlauf() {
  const [eintraege] = useState<Diktat[]>(() => verlaufLesen());
  const [details, setDetails] = useState(true);

  // Nach Tagen gruppiert, neueste zuerst (so speichert Nische)
  const gruppen = new Map<string, Diktat[]>();
  for (const e of eintraege) {
    const k = tagName(e.zeit);
    gruppen.set(k, [...(gruppen.get(k) ?? []), e]);
  }

  return (
    <List isShowingDetail={details && eintraege.length > 0} searchBarPlaceholder="Diktate durchsuchen …">
      <List.EmptyView
        icon={Icon.Microphone}
        title="Noch keine Diktate"
        description="Diktiere mit Nische, dann erscheinen die Texte hier."
      />
      {[...gruppen.entries()].map(([name, liste]) => (
        <List.Section key={name} title={name}>
          {liste.map((e) => (
            <List.Item
              key={e.id}
              icon={Icon.Microphone}
              title={e.text}
              keywords={e.text.split(/\s+/)}
              accessories={details ? [] : [{ text: uhr.format(e.zeit) }, { tag: dauerText(e.dauer) }]}
              detail={
                <List.Item.Detail
                  markdown={e.text}
                  metadata={
                    <List.Item.Detail.Metadata>
                      <List.Item.Detail.Metadata.Label
                        title="Zeit"
                        text={`${tagName(e.zeit)}, ${uhr.format(e.zeit)}`}
                      />
                      <List.Item.Detail.Metadata.Label title="Dauer" text={dauerText(e.dauer)} />
                      <List.Item.Detail.Metadata.Label title="Modell" text={e.modell} />
                      <List.Item.Detail.Metadata.Label
                        title="Wörter"
                        text={String(e.text.split(/\s+/).filter(Boolean).length)}
                      />
                    </List.Item.Detail.Metadata>
                  }
                />
              }
              actions={
                <ActionPanel>
                  <Action.Paste title="Einfügen" content={e.text} />
                  <Action.CopyToClipboard title="Kopieren" content={e.text} />
                  <Action
                    title={details ? "Details ausblenden" : "Details einblenden"}
                    icon={Icon.Sidebar}
                    shortcut={{ modifiers: ["cmd"], key: "d" }}
                    onAction={() => setDetails(!details)}
                  />
                  <Action.ShowInFinder title="Verlauf im Finder zeigen" path={verlaufDatei} />
                </ActionPanel>
              }
            />
          ))}
        </List.Section>
      ))}
    </List>
  );
}
