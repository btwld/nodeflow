import 'package:flutter/widgets.dart';
import 'package:remix/remix.dart';
import 'package:remix_ui_icons/remix_ui_icons.dart';

/// Colors for the demo chrome. Remix ships no theme, so the app owns them.
abstract final class DemoColors {
  static const Color background = Color(0xFF101013);
  static const Color bar = Color(0xFF141418);
  static const Color surface = Color(0xFF1B1B22);
  static const Color border = Color(0x22FFFFFF);
  static const Color hover = Color(0x14FFFFFF);
  static const Color pressed = Color(0x29FFFFFF);
  static const Color text = Color(0xFFE6E6EA);
  static const Color textMuted = Color(0xFFB4B4BE);
  static const Color accent = Color(0xFF3EB8C9);
}

/// Icons for the demo chrome, from the Remix icon font.
abstract final class DemoIcons {
  static const IconData back = RemixIcons.arrowLeft;
  static const IconData camera = RemixIcons.focus;
  static const IconData focus = RemixIcons.search;
  static const IconData edit = RemixIcons.edit;
  static const IconData edges = RemixIcons.activity;
  static const IconData connect = RemixIcons.link;
  static const IconData zoomOut = RemixIcons.minus;
  static const IconData zoomIn = RemixIcons.plus;
  static const IconData fit = RemixIcons.focus;
  static const IconData sync = RemixIcons.refresh;
  static const IconData selectAll = RemixIcons.group;
  static const IconData delete = RemixIcons.trash;
  static const IconData route = RemixIcons.branchFilled;
  static const IconData routeOutlined = RemixIcons.branch;
}

/// Text style for everything that does not set its own. The 20 px line height
/// keeps the demo node cards at the size the canvas tests were written for.
const TextStyle demoTextStyle = TextStyle(
  color: DemoColors.text,
  fontSize: 14,
  height: 20 / 14,
);

/// A fading page route, used for named routes and [pushDemoPage] alike.
PageRoute<T> demoPageRoute<T>(RouteSettings settings, WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    settings: settings,
    // Announces the page and moves accessibility focus into it.
    pageBuilder: (context, _, _) => Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: builder(context),
    ),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// Pushes [page] onto the nearest navigator.
void pushDemoPage(BuildContext context, Widget page) {
  Navigator.of(
    context,
  ).push(demoPageRoute<void>(const RouteSettings(), (_) => page));
}

/// A page with a title bar above its [body]. The bar shows a back button when
/// the route can be popped.
class DemoPage extends StatelessWidget {
  const DemoPage({
    super.key,
    required this.title,
    this.actions = const <Widget>[],
    required this.body,
  });

  final String title;
  final List<Widget> actions;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final canPop = ModalRoute.canPopOf(context) ?? false;
    return ColoredBox(
      color: DemoColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          RemixAppBar(
            leading: canPop
                ? DemoIconAction(
                    tooltip: 'Back',
                    icon: DemoIcons.back,
                    onPressed: () => Navigator.maybePop(context),
                  )
                // Keeps the title in line with the page content.
                : const SizedBox.shrink(),
            title: title,
            actions: actions,
            style: _appBarStyle,
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// An icon button with a tooltip, for the title bar.
class DemoIconAction extends StatelessWidget {
  const DemoIconAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return RemixTooltip(
      // The button already carries this text as its accessible name.
      tooltipChild: ExcludeSemantics(child: Text(tooltip)),
      positioning: const OverlayPositionConfig(
        sideOffset: 4,
        collisionPadding: EdgeInsets.all(8),
      ),
      style: _tooltipStyle,
      child: RemixIconButton(
        icon: icon,
        semanticLabel: tooltip,
        onPressed: onPressed,
        style: _iconButtonStyle,
      ),
    );
  }
}

/// A full-width row with an icon, a title, and a subtitle.
class DemoListItem extends StatelessWidget {
  const DemoListItem({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RemixButton(
      label: title,
      semanticLabel: '$title, $subtitle',
      leadingIcon: icon,
      onPressed: onTap,
      style: _listItemStyle,
      textBuilder: (context, spec, text) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(text, style: spec.style),
          Text(
            subtitle,
            style: const TextStyle(color: DemoColors.textMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// A text button, for dialogs and test fixtures.
class DemoTextButton extends StatelessWidget {
  const DemoTextButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return RemixButton(
      label: label,
      onPressed: onPressed,
      style: _textButtonStyle,
    );
  }
}

/// Shows a modal with a [title], a [description], and a Close button.
Future<void> showDemoDialog(
  BuildContext context, {
  required String title,
  required String description,
}) {
  return showRemixDialog<void>(
    context: context,
    barrierLabel: 'Dismiss',
    transitionDuration: const Duration(milliseconds: 150),
    builder: (context) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: IntrinsicWidth(
          child: RemixDialog(
            title: title,
            description: description,
            style: _dialogStyle,
            actions: <Widget>[
              DemoTextButton(
                label: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

final AppBarStyler _appBarStyle = AppBarStyler()
    .color(DemoColors.bar)
    .toolbar(BoxStyler().padding(.symmetric(horizontal: 8)))
    .spacing(8)
    .title(
      TextStyler().style(
        TextStyleMix()
            .color(DemoColors.text)
            .fontSize(20)
            .fontWeight(FontWeight.w500),
      ),
    );

final IconButtonStyler _iconButtonStyle = IconButtonStyler()
    .size(40, 40)
    .borderRadius(.circular(20))
    .iconColor(DemoColors.text)
    .iconSize(24)
    .onHovered(IconButtonStyler().color(DemoColors.hover))
    .onFocused(IconButtonStyler().color(DemoColors.hover))
    .onPressed(IconButtonStyler().color(DemoColors.pressed));

final TooltipStyler _tooltipStyle = TooltipStyler()
    .color(DemoColors.surface)
    .padding(.symmetric(horizontal: 8, vertical: 4))
    .borderRadius(.circular(6))
    .border(.color(DemoColors.border))
    .label(
      TextStyler().style(TextStyleMix().color(DemoColors.text).fontSize(12)),
    );

final ButtonStyler _listItemStyle = ButtonStyler()
    .mainAxisSize(MainAxisSize.max)
    .mainAxisAlignment(MainAxisAlignment.start)
    .padding(.symmetric(horizontal: 16, vertical: 12))
    .spacing(16)
    .iconColor(DemoColors.text)
    .iconSize(24)
    .labelColor(DemoColors.text)
    .labelFontSize(16)
    .onHovered(ButtonStyler().color(DemoColors.hover))
    .onFocused(ButtonStyler().color(DemoColors.hover))
    .onPressed(ButtonStyler().color(DemoColors.pressed));

final ButtonStyler _textButtonStyle = ButtonStyler()
    .padding(.symmetric(horizontal: 12, vertical: 10))
    .borderRadius(.circular(20))
    .labelColor(DemoColors.accent)
    .labelFontWeight(FontWeight.w500)
    .onHovered(ButtonStyler().color(DemoColors.hover))
    .onFocused(ButtonStyler().color(DemoColors.hover))
    .onPressed(ButtonStyler().color(DemoColors.pressed));

final DialogStyler _dialogStyle = DialogStyler()
    .color(DemoColors.surface)
    .padding(.all(24))
    .minWidth(280)
    .maxWidth(560)
    .borderRadius(.circular(16))
    .border(.color(DemoColors.border))
    .title(
      TextStyler().style(
        TextStyleMix()
            .color(DemoColors.text)
            .fontSize(22)
            .fontWeight(FontWeight.w500),
      ),
    )
    .description(
      TextStyler()
          .style(TextStyleMix().color(DemoColors.textMuted).fontSize(14))
          .wrap(.padding(.only(top: 16, bottom: 24))),
    )
    .actions(FlexBoxStyler().mainAxisAlignment(MainAxisAlignment.end));
