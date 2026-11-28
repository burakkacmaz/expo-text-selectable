import { requireNativeView, requireOptionalNativeModule } from "expo";
import type { ComponentType } from "react";

export function loadNativeText<Props extends object>(): ComponentType<Props> | null {
  const moduleName = "ExpoTextSelectable";
  return requireOptionalNativeModule(moduleName) ? requireNativeView<Props>(moduleName) : null;
}
