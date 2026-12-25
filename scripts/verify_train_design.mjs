import { readFileSync } from 'node:fs';

// Contrast is a measurable part of the visual contract, independent of Xcode.
// This does not replace rendered Dynamic Type / VoiceOver / device review.
const source = readFileSync(new URL('../ATHLTH/DesignSystem/ATHLTHTrainDesign.swift', import.meta.url), 'utf8');
const design = readFileSync(new URL('../ATHLTH/DesignSystem/ATHLTHDesign.swift', import.meta.url), 'utf8');
const train = source.slice(source.indexOf('enum ATHLTHTrainDesign {'));

function rgb(expression) {
  const hex = expression.match(/paletteColor\(0x([a-f0-9]{6})\)/i);
  if (hex) return hex[1].match(/../g).map(pair => parseInt(pair, 16) / 255);
  const components = expression.match(/Color\(red: ([\d. /]+), green: ([\d. /]+), blue: ([\d. /]+)\)/);
  if (!components) throw new Error('Missing color in ' + expression);
  return components.slice(1).map(component => {
    const [value, divisor = 1] = component.split('/').map(Number);
    return value / divisor;
  });
}

function colors(theme) {
  const palette = design.split('let ' + theme + 'Palette = Palette(')[1].split('\n    )')[0];
  const token = name => rgb(palette.split(name + ': ')[1].split('\n')[0]);
  const fallback = name => rgb(train.split('static var ' + name + ': Color')[1].split('\n')[0]);
  const cool = name => rgb(design.split('static var ' + name + ': Color')[1].split('\n')[0]);
  return {
    ink: theme === 'original' ? fallback('ink') : token('primaryText'),
    inkLift: theme === 'original' ? fallback('inkLift') : token('accentDeep'),
    secondary: theme === 'midnightNavy' ? cool('mutedText') : fallback('secondary'),
    paper: theme === 'midnightNavy' ? cool('card') : fallback('paper'),
    canvas: theme === 'midnightNavy' ? cool('canvasTop') : fallback('canvas'),
    bronze: token('planGoldInk'),
    paleGold: token('planPaleGold'),
    action: token('accent'),
    premium: token('premiumGold')
  };
}
function luminance(rgb) {
  const linear = rgb.map(value => value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4);
  return linear[0] * 0.2126 + linear[1] * 0.7152 + linear[2] * 0.0722;
}
function contrast(first, second) {
  const values = [luminance(first), luminance(second)].sort((a, b) => b - a);
  return (values[0] + 0.05) / (values[1] + 0.05);
}
for (const theme of ['original', 'champagne', 'midnightNavy']) {
  const values = colors(theme);
  const white = [1, 1, 1];
  function check(text, background, label) {
    const ratio = contrast(text, background);
    console.log(theme, label, ratio.toFixed(2));
    if (!(ratio >= 4.5)) process.exitCode = 1;
  }
  for (const foreground of ['ink', 'secondary', 'bronze']) {
    for (const background of ['paper', 'canvas', 'paleGold']) {
      check(values[foreground], values[background], foreground + ' on ' + background);
    }
  }
  for (const background of ['ink', 'inkLift', 'action']) {
    check(white, values[background], 'white on ' + background);
    check(values.paleGold, values[background], 'light on ' + background);
  }
  check(theme === 'midnightNavy' ? white : values.ink, values.premium, 'premium button');
}

// Read actual Watch tokens in the order of WatchTheme.themed arguments:
// light pages during a workout, dark pages on Home.
const watchSource = readFileSync(new URL('../ATHLTHWatchExtension/WatchTheme.swift', import.meta.url), 'utf8');
const [daySource, nightSource] = watchSource.split('enum WatchNightTheme {');
for (const [index, theme] of ['champagne', 'midnightNavy', 'original'].entries()) {
  function token(source, name) {
    const args = source.split('static var ' + name + ': Color { themed(')[1].split(')')[0];
    return rgb('paletteColor(' + args.split(', ')[index] + ')');
  }
  function check(label, text, background) {
    const ratio = contrast(text, background);
    console.log(theme, 'Watch', label, ratio.toFixed(2));
    if (!(ratio >= 4.5)) process.exitCode = 1;
  }
  const white = [1, 1, 1];
  for (const name of ['planInk','planSecondary','muted','liveStrengthReps','liveStrengthLoad']) {
    check(name, token(daySource, name), token(daySource, 'planCanvas'));
  }
  for (const background of ['canvas', 'surface', 'tile']) {
    check('white on night ' + background, white, token(nightSource, background));
    check('accent on night ' + background, token(nightSource, 'accent'), token(nightSource, background));
    check('secondary on night ' + background, token(nightSource, 'secondary'), token(nightSource, background));
  }
  check('white on night action', white, token(nightSource, 'action'));
  check('start button', token(nightSource, 'onPrimary'), white);
}
