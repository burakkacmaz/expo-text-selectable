import React, { Children, Fragment, isValidElement } from "react";
import { loadNativeText } from "./nativeView";
import {
  Platform,
  processColor,
  StyleSheet,
  Text,
  View,
  useWindowDimensions,
  type StyleProp,
  type TextProps,
  type TextStyle,
  type ViewProps,
  type ViewStyle,
} from "react-native";

type InlineStyle = Pick<TextStyle, "color" | "fontFamily" | "fontSize" | "fontWeight" | "letterSpacing">;

export interface SelectableTextSpanProps {
  children?: React.ReactNode;
  style?: StyleProp<InlineStyle>;
}

type SelectableTextStyle = ViewStyle & InlineStyle & Pick<TextStyle, "lineHeight" | "textAlign" | "writingDirection">;

export type SelectableTextSystemAction =
  | "copy" | "share" | "look-up" | "translate" | "search-web"
  | "select-all" | "read-aloud";

const systemActions = new Set<string>([
  "copy", "share", "look-up", "translate", "search-web", "select-all", "read-aloud",
]);

export type SelectableTextMenuItem = string | {
  action: string;
  title?: string;
  system?: boolean;
  minLength?: number;
  maxLength?: number;
};

export type SelectableTextSelection = {
  text: string;
  start: number;
  end: number;
  length: number;
};

export type SelectableTextMenuEvent = SelectableTextSelection & { action: string };

export type SelectableTextProps = Pick<
  TextProps,
  "accessibilityLabel" | "allowFontScaling" | "ellipsizeMode" | "maxFontSizeMultiplier" | "numberOfLines" | "testID"
> & {
  children?: React.ReactNode;
  style?: StyleProp<SelectableTextStyle>;
  preserveSystemMenu?: boolean;
  menuItems?: readonly SelectableTextMenuItem[];
  onSelectionChange?: (selection: SelectableTextSelection) => void;
  onMenuItemPress?: (event: SelectableTextMenuEvent) => void;
};

type Run = InlineStyle & { text: string };

type NativeProps = ViewProps & {
  preserveSystemMenu?: boolean;
  menuItems?: Exclude<SelectableTextMenuItem, string>[];
  onSelectionChange?: (event: { nativeEvent: SelectableTextSelection }) => void;
  onMenuItemPress?: (event: { nativeEvent: SelectableTextMenuEvent }) => void;
  content: {
    runs: (Omit<Run, "fontWeight"> & { fontWeight?: string })[];
    fontSize?: number;
    lineHeight?: number;
    color?: TextStyle["color"];
    alignment?: TextStyle["textAlign"];
    writingDirection?: TextStyle["writingDirection"];
    numberOfLines: number;
    ellipsizeMode?: TextProps["ellipsizeMode"];
  };
};

const NativeText = loadNativeText<NativeProps>();

function normalizeMenuItem(item: SelectableTextMenuItem) {
  return typeof item === "string" ? { action: item, system: systemActions.has(item) } : item;
}

function nativeColor(color: TextStyle["color"]): TextStyle["color"] {
  if (Platform.OS !== "android") return color;
  const processed = processColor(color);
  return typeof processed === "number" ? processed : undefined;
}

function Span({ children, style }: SelectableTextSpanProps) {
  return <Text style={style}>{children}</Text>;
}

function collectRuns(children: React.ReactNode, style: InlineStyle): Run[] | null {
  const runs: Run[] = [];
  for (const child of Children.toArray(children)) {
    if (typeof child === "string" || typeof child === "number") {
      const text = String(child);
      if (text.length) runs.push({ ...style, text });
      continue;
    }

    if (!isValidElement<SelectableTextSpanProps>(child) ||
        (child.type !== Span && child.type !== Fragment)) {
      return null;
    }

    const nestedStyle = StyleSheet.flatten(child.props.style);
    const nestedRuns = collectRuns(child.props.children, { ...style, ...nestedStyle });
    if (!nestedRuns) return null;
    runs.push(...nestedRuns);
  }
  return runs;
}

function SelectableTextRoot({
  children,
  style,
  accessibilityLabel,
  testID,
  allowFontScaling = true,
  maxFontSizeMultiplier,
  numberOfLines,
  ellipsizeMode = "tail",
  preserveSystemMenu,
  menuItems,
  onSelectionChange,
  onMenuItemPress,
}: SelectableTextProps) {
  const { fontScale } = useWindowDimensions();
  const textProps = { allowFontScaling, maxFontSizeMultiplier, numberOfLines, ellipsizeMode };
  const {
    fontFamily,
    fontSize = 14,
    fontWeight,
    letterSpacing,
    color,
    lineHeight,
    textAlign,
    writingDirection,
    ...layoutStyle
  } = StyleSheet.flatten(style) ?? {};
  const needsNativeSelection = Platform.OS === "ios" || menuItems !== undefined || onSelectionChange !== undefined;
  const runs = NativeText && needsNativeSelection
    ? collectRuns(children, { fontFamily, fontSize, fontWeight, letterSpacing, color })
    : null;

  if (!NativeText || !runs?.length) {
    return (
      <Text {...textProps} style={style} accessibilityLabel={accessibilityLabel} testID={testID} selectable>
        {children}
      </Text>
    );
  }

  const maxScale = maxFontSizeMultiplier && maxFontSizeMultiplier >= 1
    ? Math.min(fontScale, maxFontSizeMultiplier)
    : fontScale;
  const scale = allowFontScaling ? maxScale : 1;
  let offset = 0;

  return (
    <View style={layoutStyle} testID={testID}>
      <View>
        <Text
          {...textProps}
          accessible={false}
          accessibilityElementsHidden
          style={{ fontSize, fontFamily, fontWeight, letterSpacing, lineHeight, textAlign, writingDirection, color: "transparent", opacity: Platform.OS === "android" ? 0 : undefined }}
        >
          {runs.map(({ text, color: _color, ...runStyle }) => {
            const start = offset;
            offset += text.length;
            return <Text key={start} style={runStyle}>{text}</Text>;
          })}
        </Text>
        <NativeText
          style={StyleSheet.absoluteFill}
          accessibilityLabel={accessibilityLabel}
          preserveSystemMenu={preserveSystemMenu}
          menuItems={menuItems?.map(normalizeMenuItem)}
          onSelectionChange={onSelectionChange && ((event) => onSelectionChange(event.nativeEvent))}
          onMenuItemPress={onMenuItemPress && ((event) => onMenuItemPress(event.nativeEvent))}
          content={{
            runs: runs.map((run) => ({
              ...run,
              color: nativeColor(run.color),
              fontWeight: run.fontWeight === undefined ? undefined : String(run.fontWeight),
              fontSize: run.fontSize === undefined ? undefined : run.fontSize * scale,
              letterSpacing: run.letterSpacing === undefined ? undefined : run.letterSpacing * scale,
            })),
            fontSize: fontSize * scale,
            lineHeight: lineHeight === undefined ? undefined : lineHeight * scale,
            color: nativeColor(color),
            alignment: textAlign,
            writingDirection,
            numberOfLines: numberOfLines ?? 0,
            ellipsizeMode,
          }}
        />
      </View>
    </View>
  );
}

export const SelectableText = Object.assign(SelectableTextRoot, { Span });
