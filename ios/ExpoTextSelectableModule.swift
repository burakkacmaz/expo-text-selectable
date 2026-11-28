import ExpoModulesCore
import UIKit

struct SelectableTextRun: Record {
  @Field var text: String = ""
  @Field var fontFamily: String? = nil
  @Field var fontWeight: String? = nil
  @Field var fontSize: Double? = nil
  @Field var letterSpacing: Double? = nil
  @Field var color: UIColor? = nil
}

struct SelectableTextContent: Record {
  @Field var runs: [SelectableTextRun]? = nil
  @Field var text: String = ""
  @Field var fontFamily: String = ""
  @Field var fontSize: Double = 14
  @Field var lineHeight: Double? = nil
  @Field var letterSpacing: Double? = nil
  @Field var color: UIColor? = nil
  @Field var alignment: String = "auto"
  @Field var writingDirection: String = "auto"
  @Field var numberOfLines: Int = 0
  @Field var ellipsizeMode: String = "tail"
}

struct SelectableTextMenuItem: Record {
  @Field var action: String = ""
  @Field var title: String? = nil
  @Field var system: Bool = false
  @Field var minLength: Int? = nil
  @Field var maxLength: Int? = nil
}

final class ExpoTextSelectableView: ExpoView, UITextViewDelegate, UIGestureRecognizerDelegate {
  let onSelectionChange = EventDispatcher()
  let onMenuItemPress = EventDispatcher()
  var preserveSystemMenu = false
  var menuItems: [SelectableTextMenuItem]?
  private var previousSelection: NSRange?
  private let textView = UITextView(usingTextLayoutManager: false)
  private lazy var outsideTap = UITapGestureRecognizer(target: self, action: #selector(clearSelection))

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    textView.isEditable = false
    textView.isSelectable = true
    textView.isScrollEnabled = false
    textView.backgroundColor = .clear
    textView.textContainerInset = .zero
    textView.textContainer.lineFragmentPadding = 0
    textView.delegate = self
    addSubview(textView)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    updateOutsideTap()
  }

  func textViewDidChangeSelection(_ textView: UITextView) {
    updateOutsideTap()
    let range = textView.selectedRange
    let selection = selectionPayload(range)
    let activeRange = selection["length"] as? Int == 0 ? nil : range
    guard activeRange != previousSelection else { return }
    previousSelection = activeRange
    onSelectionChange(selection)
  }

  private func selectionPayload(_ range: NSRange) -> [String: Any] {
    let content = (textView.text ?? "") as NSString
    guard range.location != NSNotFound, range.location <= content.length,
          range.length <= content.length - range.location else {
      return ["text": "", "start": 0, "end": 0, "length": 0]
    }
    let selected = content.substring(with: range)
    return ["text": selected, "start": range.location, "end": NSMaxRange(range), "length": selected.count]
  }

  func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                suggestedActions: [UIMenuElement]) -> UIMenu? {
    guard let menuItems, range.length > 0 else { return nil }
    let selection = selectionPayload(range)
    let length = selection["length"] as? Int ?? 0
    let eligibleItems = menuItems.filter {
      !$0.action.isEmpty && length >= max(1, $0.minLength ?? 1) && length <= ($0.maxLength ?? Int.max)
    }
    let requestedSystemActions = Set(eligibleItems.filter(\.system).map(\.action))
    var matchedActions = Set<String>()
    let systemMenu = preserveSystemMenu ? suggestedActions : suggestedActions.compactMap {
      filterSystemElement($0, requested: requestedSystemActions, matched: &matchedActions)
    }
    let actions: [UIAction] = eligibleItems.compactMap { item in
      if item.system {
        guard !preserveSystemMenu, !matchedActions.contains(item.action),
              item.action == "copy" || item.action == "share" else { return nil }
      }
      let title = item.title ?? item.action.replacingOccurrences(of: "-", with: " ").capitalized
      let icon = item.system ? UIImage(systemName: item.action == "copy" ? "doc.on.doc" : "square.and.arrow.up") : nil
      return UIAction(title: title, image: icon) { [weak self] _ in
        guard let self, let text = selection["text"] as? String else { return }
        switch item.action {
        case "copy":
          UIPasteboard.general.string = text
        case "share":
          if let presenter = self.appContext?.utilities?.currentViewController() {
            let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = self.textView
            sheet.popoverPresentationController?.sourceRect = self.textView.bounds
            presenter.present(sheet, animated: true)
          }
        default:
          break
        }
        var event = selection
        event["action"] = item.action
        self.onMenuItemPress(event)
      }
    }
    if preserveSystemMenu && actions.isEmpty { return nil }
    let customSection = UIMenu(options: .displayInline, children: actions)
    return UIMenu(children: actions.isEmpty ? systemMenu : systemMenu + [customSection])
  }

  private func filterSystemElement(
    _ element: UIMenuElement, requested: Set<String>, matched: inout Set<String>
  ) -> UIMenuElement? {
    if let action = systemAction(for: element), requested.contains(action),
       !(element is UIMenu && action == "look-up") {
      matched.insert(action)
      return element
    }
    guard let menu = element as? UIMenu else { return nil }
    let children = menu.children.compactMap {
      filterSystemElement($0, requested: requested, matched: &matched)
    }
    if children.isEmpty, menu.identifier == .lookup, menu.children.count == 1,
       requested.contains("look-up"), let child = menu.children.first, systemAction(for: child) == nil {
      matched.insert("look-up")
      return menu
    }
    return children.isEmpty ? nil : menu.replacingChildren(children)
  }

  private func systemAction(for element: UIMenuElement) -> String? {
    let identifier: String
    switch element {
    case let command as UICommand:
      let selector = NSStringFromSelector(command.action)
      switch selector {
      case "copy:": return "copy"
      case "selectAll:": return "select-all"
      default: identifier = selector
      }
    case let action as UIAction:
      identifier = action.identifier.rawValue
    case let menu as UIMenu:
      switch menu.identifier {
      case .lookup: return "look-up"
      case .share: return "share"
      case .speech: return "read-aloud"
      default: return nil
      }
    default:
      return nil
    }
    // UIKit exposes selectors and action identifiers, but some text services use OS-specific names.
    let name = identifier.lowercased().filter { $0.isLetter }
    if name.contains("translate") || name.contains("translation") { return "translate" }
    if name.contains("lookup") || name.contains("define") { return "look-up" }
    if name.contains("searchweb") || name.contains("websearch") { return "search-web" }
    if name.contains("selectall") { return "select-all" }
    if name.contains("readaloud") || name.contains("speak") { return "read-aloud" }
    if name.hasSuffix("copy") || name.hasSuffix("copytext") { return "copy" }
    if name.contains("share") { return "share" }

    // Some services expose a generated action identifier. Use their English labels when available.
    switch element.title.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".… ")) {
    case "copy": return "copy"
    case "share": return "share"
    case "look up": return "look-up"
    case "translate": return "translate"
    case "search web": return "search-web"
    case "select all": return "select-all"
    case "read aloud", "speak": return "read-aloud"
    default: return nil
    }
  }

  private func updateOutsideTap() {
    let selectionWindow = textView.selectedRange.length > 0 ? window : nil
    guard outsideTap.view !== selectionWindow else { return }
    outsideTap.view?.removeGestureRecognizer(outsideTap)
    outsideTap.delegate = self
    outsideTap.cancelsTouchesInView = false
    selectionWindow?.addGestureRecognizer(outsideTap)
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard let touchedView = touch.view else { return false }
    return !touchedView.isDescendant(of: textView)
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    true
  }

  @objc private func clearSelection() {
    textView.selectedTextRange = nil
    textView.resignFirstResponder()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    textView.frame = bounds
  }

  private func resolveFont(_ family: String, size: CGFloat) -> UIFont {
    let fontName = UIFont.fontNames(forFamilyName: family).first ?? family
    return UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
  }

  private func resolveRunFont(_ run: SelectableTextRun, content: SelectableTextContent) -> UIFont {
    let family = run.fontFamily ?? content.fontFamily
    let size = CGFloat(run.fontSize ?? content.fontSize)
    let font = resolveFont(family, size: size)
    guard let fontWeight = run.fontWeight else { return font }

    let weights: [String: UIFont.Weight] = [
      "100": .ultraLight, "200": .thin, "300": .light, "400": .regular,
      "500": .medium, "600": .semibold, "700": .bold, "800": .heavy,
      "900": .black, "normal": .regular, "bold": .bold, "ultralight": .ultraLight,
      "thin": .thin, "light": .light, "regular": .regular, "medium": .medium,
      "semibold": .semibold, "heavy": .heavy, "black": .black
    ]
    guard let weight = weights[fontWeight] else { return font }
    if family.isEmpty { return .systemFont(ofSize: size, weight: weight) }

    let descriptor = UIFontDescriptor(fontAttributes: [
      .family: font.familyName,
      .traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue]
    ])
    return UIFont(descriptor: descriptor, size: size)
  }

  func setContent(_ content: SelectableTextContent) {
    let font = resolveFont(content.fontFamily, size: content.fontSize)
    let paragraph = NSMutableParagraphStyle()

    let isRTL = content.writingDirection == "rtl" ||
      (content.writingDirection == "auto" && effectiveUserInterfaceLayoutDirection == .rightToLeft)
    switch content.alignment {
    case "start": paragraph.alignment = isRTL ? .right : .left
    case "end": paragraph.alignment = isRTL ? .left : .right
    case "left": paragraph.alignment = .left
    case "right": paragraph.alignment = .right
    case "center": paragraph.alignment = .center
    case "justify": paragraph.alignment = .justified
    default: paragraph.alignment = .natural
    }

    switch content.writingDirection {
    case "ltr": paragraph.baseWritingDirection = .leftToRight
    case "rtl": paragraph.baseWritingDirection = .rightToLeft
    default: paragraph.baseWritingDirection = .natural
    }

    var attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: content.color ?? UIColor.label,
      .paragraphStyle: paragraph
    ]
    if let lineHeight = content.lineHeight {
      paragraph.minimumLineHeight = lineHeight
      paragraph.maximumLineHeight = lineHeight
      attributes[.baselineOffset] = (CGFloat(lineHeight) - font.lineHeight) / 2
    }
    if let letterSpacing = content.letterSpacing {
      attributes[.kern] = letterSpacing
    }

    textView.textContainer.maximumNumberOfLines = max(0, content.numberOfLines)
    switch (content.numberOfLines, content.ellipsizeMode) {
    case (0, _): textView.textContainer.lineBreakMode = .byWordWrapping
    case (_, "head"): textView.textContainer.lineBreakMode = .byTruncatingHead
    case (_, "middle"): textView.textContainer.lineBreakMode = .byTruncatingMiddle
    case (_, "clip"): textView.textContainer.lineBreakMode = .byClipping
    default: textView.textContainer.lineBreakMode = .byTruncatingTail
    }

    let attributedText = NSMutableAttributedString(string: "")
    if let runs = content.runs {
      let fonts = runs.map { run in
        resolveRunFont(run, content: content)
      }
      if let lineHeight = content.lineHeight, let tallestFont = fonts.map(\.lineHeight).max() {
        attributes[.baselineOffset] = (lineHeight - tallestFont) / 2
      }
      for (run, runFont) in zip(runs, fonts) {
        var runAttributes = attributes
        runAttributes[.font] = runFont
        runAttributes[.foregroundColor] = run.color ?? content.color ?? UIColor.label
        if let spacing = run.letterSpacing {
          runAttributes[.kern] = spacing
        }
        attributedText.append(NSAttributedString(string: run.text, attributes: runAttributes))
      }
    } else {
      attributedText.append(NSAttributedString(string: content.text, attributes: attributes))
    }
    if textView.attributedText != attributedText {
      textView.attributedText = attributedText
    }
  }
}

public final class ExpoTextSelectableModule: Module {
  public func definition() -> ModuleDefinition {
    Name("ExpoTextSelectable")

    View(ExpoTextSelectableView.self) {
      Events("onSelectionChange", "onMenuItemPress")
      Prop("preserveSystemMenu") { (view: ExpoTextSelectableView, preserve: Bool?) in
        view.preserveSystemMenu = preserve ?? false
      }
      Prop("menuItems") { (view: ExpoTextSelectableView, items: [SelectableTextMenuItem]?) in
        view.menuItems = items
      }
      Prop("content") { (view: ExpoTextSelectableView, content: SelectableTextContent) in
        view.setContent(content)
      }
    }
  }
}
