# expo-text-selectable

Read-only text with native selection handles and menus on iOS and Android. Inline spans share a single selection range, so you can copy across formatting boundaries. Both platforms support system menu actions and custom actions. On Android, basic selection uses React Native's selectable text. The module uses its native Android view when you request menu items or selection events.

### iOS system menu

<img src="docs/ios-system-menu.gif" width="280" alt="Dragging from the first word to the full sentence in plain and styled text, then expanding the iOS system menu">

### iOS custom actions with system Copy

<img src="docs/ios-custom-menu.gif" width="280" alt="Dragging from the first word to the full sentence in plain and styled text, then expanding custom actions with system Copy">

## Installation

```sh
npm install expo-text-selectable
```

Custom menus and selection events require a native build that includes the module. Rebuild your app after installing it. Expo Go uses React Native's selectable text. Web keeps the existing selectable text behavior.

## Usage

```tsx
import { StatusBar } from "expo-status-bar";
import {
  SelectableText,
  type SelectableTextMenuEvent,
  type SelectableTextMenuItem,
  type SelectableTextSelection,
} from "expo-text-selectable";
import { useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { SafeAreaView } from "react-native-safe-area-context";

const actions = [
  "copy",
  { action: "highlight", title: "Highlight" },
  { action: "ask", title: "Ask AI" },
  { action: "search", title: "Search" },
  { action: "note", title: "Add Note" },
] satisfies readonly SelectableTextMenuItem[];

export default function SelectionDemo() {
  const [custom, setCustom] = useState(false);
  const [result, setResult] = useState("");
  const props = {
    menuItems: custom ? actions : undefined,
    onSelectionChange: ({ text, start, end, length }: SelectableTextSelection) => {
      if (length) setResult(`${text} · [${start}, ${end}] · ${length}`);
    },
    onMenuItemPress: ({ action, text }: SelectableTextMenuEvent) => setResult(`${action} · ${text}`),
  };

  return (
    <SafeAreaView style={styles.screen}>
      <StatusBar style="dark" />
      <View style={styles.content}>
        <Text style={styles.title}>Text selection</Text>
        <Pressable
          accessibilityRole="button"
          onPress={() => {
            setCustom(!custom);
            setResult("");
          }}
          style={styles.toggle}
        >
          <Text style={styles.label}>{custom ? "Custom actions + system Copy" : "System actions"}</Text>
        </Pressable>
        <View style={styles.card}>
          <Text style={styles.label}>Plain text</Text>
          <SelectableText {...props} style={styles.text}>
            Explore Istanbul together.
          </SelectableText>
        </View>
        <View style={styles.card}>
          <Text style={styles.label}>Styled spans</Text>
          <SelectableText {...props} style={styles.text}>
            {"Explore "}
            <SelectableText.Span style={styles.accent}>Istanbul</SelectableText.Span>
            {" together."}
          </SelectableText>
        </View>
        <Text style={styles.result}>{result || "Press and hold a word to select it."}</Text>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: "#f4f6fa" },
  content: { flex: 1, justifyContent: "center", padding: 24, gap: 20 },
  title: { color: "#162344", fontSize: 32, fontWeight: "700" },
  toggle: { alignSelf: "flex-start", backgroundColor: "#dce6fc", padding: 12, borderRadius: 10 },
  card: { backgroundColor: "#fff", borderRadius: 14, padding: 16, gap: 12 },
  label: { color: "#334d7c", fontSize: 14, fontWeight: "700" },
  text: { color: "#162344", fontSize: 21, lineHeight: 28 },
  accent: { color: "#315ac2", fontWeight: "700" },
  result: { color: "#334d7c", fontSize: 14 },
});
```

Plain strings, numbers, fragments, and nested spans are supported. Inline styling covers color, font family, font size, font weight, and letter spacing. The root also supports line height, alignment, writing direction, line limits, and font scaling. Custom fonts are loaded by the host application.

On iOS, tap outside the text to clear the selection.

Arbitrary React elements inside the text use the React Native fallback.

## Native selection menu

In the demo, switch to **Custom actions + system Copy** to keep the native Copy action alongside Highlight, Ask AI, Search, and Add Note.

Omit `menuItems` to show the full system menu. When a list is provided, the menu shows only the requested actions. Built-in system keys are `copy`, `share`, `look-up`, `translate`, `search-web`, `select-all`, and `read-aloud`. The OS, locale, and installed text services determine which actions are available. Set `preserveSystemMenu` to keep all available system actions and append application actions.

String system keys use the operating system action when available. System actions run directly without calling `onMenuItemPress`. If the system does not supply Copy or Share, the module can perform those operations through its clipboard or share-sheet fallback. An object such as `{ action: "translate", title: "Translate in App" }` defines an application action. Use `system: true` on an object to apply inclusive `minLength` and `maxLength` limits to a system action in filtered mode.

Web and builds without the native view use selectable React Native `Text`. Custom menu props and callbacks apply to the native view.

`start` and `end` are UTF-16 offsets compatible with JavaScript's `slice`. The end offset is exclusive. `length` counts grapheme clusters. Clearing the selection emits an empty string with length zero.

## Expo SDK compatibility

The npm peer dependencies support Expo SDKs 52–58 with their matching React Native versions. The Expo SDK 58 entry in `devDependencies` is used to build the library locally. New Architecture selection and menu actions were verified on iOS and Android with Expo SDKs 52–57 and on Android with SDK 58. The native iOS module requires iOS 16.4 or later.

## License

MIT
