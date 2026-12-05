#!/bin/bash
# Create the "omarchy-duo" Plymouth theme: the stock Omarchy theme (images are
# symlinked, script is copied) plus hooks that:
#   - pick the top screen deterministically (portrait head, else largest area)
#   - centre the splash on that head's own X/Y/width/height
#   - park every other head off-canvas so it only shows the background colour
# If no head can be identified, the stock layout is left alone (logo may appear
# on both screens) rather than showing nothing.
#
# A previous revision pointed ScriptFile at omarchy.script, which was never
# installed, so Plymouth loaded no theme and the logo disappeared from both
# screens. ScriptFile now points at omarchy-duo.script, and omarchy.script is
# also installed as a symlink to the same file.
#
# Usage (root): install-omarchy-duo-theme.sh [apply]   ("apply" switches plymouthd.conf)
set -euo pipefail
SRC=/usr/share/plymouth/themes/omarchy
DST=/usr/share/plymouth/themes/omarchy-duo
# Allow an override for offline tests.
if [ "${OMARCHY_DUO_THEME_SRC:-}" != "" ]; then SRC="$OMARCHY_DUO_THEME_SRC"; fi
if [ "${OMARCHY_DUO_THEME_DST:-}" != "" ]; then DST="$OMARCHY_DUO_THEME_DST"; fi

mkdir -p "$DST"
for f in "$SRC"/*.png; do
  ln -sfn "$f" "$DST/$(basename "$f")"
done

cat > "$DST/omarchy-duo.plymouth" <<PLY
[Plymouth Theme]
Name=Omarchy Duo
Description=Omarchy splash screen, Duo Lite top-screen only.
ModuleName=script

[script]
ImageDir=$DST
ScriptFile=$DST/omarchy-duo.script
ConsoleLogBackgroundColor=0x1a1b26
MonospaceFont=Cantarell 11
Font=Cantarell 11
PLY

python3 - "$SRC/omarchy.script" "$DST/omarchy-duo.script" <<'PY'
import sys

s = open(sys.argv[1]).read()

helpers = '''# Duo Lite: show the splash only on the top screen (DSI-1).
# Prefer a portrait head (height > width). Fall back to the largest area.
# If no head can be identified, leave the stock layout alone.
global.canvas_width = 0;
global.canvas_height = 0;
global.origin_x = 0;
global.origin_y = 0;
global.main_index = -1;

fun duo_pick_main_display() {
  global.main_index = -1;
  main_area = 0;
  main_is_portrait = 0;
  for (i = 0; i < 8; i++) {
    w = Window.GetWidth(i);
    if (w) {
      h = Window.GetHeight(i);
      area = w * h;
      portrait = 0;
      if (h > w) {
        portrait = 1;
      }
      take = 0;
      if (global.main_index < 0) {
        take = 1;
      } else {
        if (portrait > main_is_portrait) {
          take = 1;
        }
        if (portrait == main_is_portrait && area > main_area) {
          take = 1;
        }
      }
      if (take) {
        global.main_index = i;
        main_area = area;
        main_is_portrait = portrait;
      }
    }
  }
}

fun duo_park_other_displays() {
  if (global.main_index < 0) {
    return;
  }
  for (i = 0; i < 8; i++) {
    w = Window.GetWidth(i);
    if (w && i != global.main_index) {
      Window.SetX(i, 20000);
      Window.SetY(i, 20000);
    }
  }
}

'''

marker = 'fun refresh_callback() {\n'
assert marker in s, 'refresh_callback marker missing'
# Re-run layout when the combined canvas changes, not the per-head layout size.
old_refresh_check = '''  if (Window.GetWidth() != global.layout_width || Window.GetHeight() != global.layout_height) {
    layout();
  }'''
new_refresh_check = '''  if (Window.GetWidth() != global.canvas_width || Window.GetHeight() != global.canvas_height) {
    layout();
  }'''
assert old_refresh_check in s, 'refresh size check missing'
s = s.replace(old_refresh_check, new_refresh_check, 1)
s = s.replace(marker, helpers + marker, 1)

old_layout_init = '''  global.layout_width = Window.GetWidth();
  global.layout_height = Window.GetHeight();
'''
new_layout_init = '''  global.canvas_width = Window.GetWidth();
  global.canvas_height = Window.GetHeight();
  global.layout_width = global.canvas_width;
  global.layout_height = global.canvas_height;
  global.origin_x = 0;
  global.origin_y = 0;
  duo_pick_main_display();
  if (global.main_index >= 0) {
    global.layout_width = Window.GetWidth(global.main_index);
    global.layout_height = Window.GetHeight(global.main_index);
    global.origin_x = Window.GetX(global.main_index);
    global.origin_y = Window.GetY(global.main_index);
  }
'''
assert old_layout_init in s, 'layout init missing'
s = s.replace(old_layout_init, new_layout_init, 1)

# Offset every absolute placement that used the combined-canvas origin.
replacements = [
    ('shutdown.sprite.SetX(global.layout_width / 2 - shutdown.width / 2);',
     'shutdown.sprite.SetX(global.origin_x + global.layout_width / 2 - shutdown.width / 2);'),
    ('shutdown.sprite.SetY(global.layout_height / 2 - shutdown.height / 2);',
     'shutdown.sprite.SetY(global.origin_y + global.layout_height / 2 - shutdown.height / 2);'),
    ('logo.sprite.SetX(global.layout_width / 2 - logo.image.GetWidth() / 2);',
     'logo.sprite.SetX(global.origin_x + global.layout_width / 2 - logo.image.GetWidth() / 2);'),
    ('logo.sprite.SetY(global.layout_height / 2 - logo.image.GetHeight() / 2);',
     'logo.sprite.SetY(global.origin_y + global.layout_height / 2 - logo.image.GetHeight() / 2);'),
    ('entry.x = global.layout_width / 2 - entry.image.GetWidth() / 2;',
     'entry.x = global.origin_x + global.layout_width / 2 - entry.image.GetWidth() / 2;'),
    ('progress_box.x = global.layout_width / 2 - progress_box.image.GetWidth() / 2;',
     'progress_box.x = global.origin_x + global.layout_width / 2 - progress_box.image.GetWidth() / 2;'),
    ('progress_bar.x = global.layout_width / 2 - progress_bar.original_image.GetWidth() / 2;',
     'progress_bar.x = global.origin_x + global.layout_width / 2 - progress_bar.original_image.GetWidth() / 2;'),
]
for old, new in replacements:
    assert old in s, 'missing placement line: ' + old
    s = s.replace(old, new, 1)

# Park other heads after the first layout, and if a later layout() runs.
# The stock script ends the layout function then calls layout(); insert park
# at the end of layout() by hooking the closing of progress_bar placement
# is fragile, so call it immediately after every layout() invocation.
# There is a closing of layout() followed by a top-level layout(); call.
# Add the park call at the end of layout() by finding the function close
# just before the top-level layout();
tail_close = None
# Insert duo_park_other_displays(); as the last statement of layout().
# layout() ends, then a blank line, then "layout();"
needle = '\n}\n\nlayout();\n'
assert needle in s, 'layout() close + call missing'
# We need to insert before that closing brace of layout(). The last "}\n\nlayout();"
# should be unique enough; to be safer, only replace the last occurrence.
idx = s.rfind(needle)
assert idx != -1
s = s[:idx] + '\n  duo_park_other_displays();\n}\n\nlayout();\n' + s[idx + len(needle):]

open(sys.argv[2], 'w').write(s)
print('wrote', sys.argv[2], 'bytes', len(s))
PY

ln -sfn "$DST/omarchy-duo.script" "$DST/omarchy.script"

if [ "${1:-}" = apply ]; then
  if [ -f /etc/plymouth/plymouthd.conf ]; then
    cp -n /etc/plymouth/plymouthd.conf /etc/plymouth/plymouthd.conf.bak-boot2 2>/dev/null || true
  fi
  if [ -f /etc/plymouth/plymouthd.conf ]; then
    sed -i 's/^Theme=.*/Theme=omarchy-duo/' /etc/plymouth/plymouthd.conf
  else
    mkdir -p /etc/plymouth
    printf '[Daemon]\nTheme=omarchy-duo\n' > /etc/plymouth/plymouthd.conf
  fi
fi
