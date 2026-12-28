{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Data.Bifunctor (first)
import Seki
import System.Environment (getEnv, lookupEnv)

main :: IO ()
main = do
  configHome <-
    lookupEnv "XDG_CONFIG_HOME" >>= \case
      Just directory@('/' : _) -> pure directory
      _ -> (<> "/.config") <$> getEnv "HOME"
  either fail seki (myConfig (configHome <> "/seki/keymap.xkb"))

myConfig :: FilePath -> Either String (Config StdLayouts)
myConfig keymap = do
  let (padWidth, padHeight) = (1280, 800)
  padRect <- first show (mkSize padWidth padHeight >>= mkRect (Point ((1920 - padWidth) `div` 2) ((1200 - padHeight) `div` 2)))
  anyKeyboard <- first show (compileDevicePattern "*")
  touchpad <- first show (compileDevicePattern "ELAN06C7:00 04F3:3193 Touchpad")
  pure $
    additionalKeys
      def
        { modMask = Mod4
        , terminal = "alacritty -o font.size=13.33"
        , workspaces = ["term", "emacs", "Web", "4", "5", "6", "7", "8", "9"]
        , borders = BorderConfig{borderWidth = 1, focusedBorderColor = opaque 0xff 0 0, unfocusedBorderColor = opaque 0 0 0xdd}
        , layoutHook = tiled ||| Mirror tiled ||| Full
        , manageHook =
            composeAll
              [ appId =? "Emacs" --> doShift "emacs"
              , appId =? "Discord" --> doShift "4"
              , appId =? "Steam" --> doShift "5"
              , defaultManageHook
              ]
        , startupHook = do
            spawnOnce "/usr/lib/polkit-kde-authentication-agent-1"
            spawnOnce "waybar"
            spawnOnce "swaybg -i /usr/share/backgrounds/archlinux/wave.png -m fill"
            spawnOnce "fcitx5"
            spawnOnce "swayidle -w timeout 600 'swaylock -f'"
        , scratchpads = [Scratchpad "term" "alacritty -o font.size=13.33 --class seki-scratchpad" (appId =? "seki-scratchpad") (OutputRect padRect)]
        , inputRules =
            [ InputRule anyKeyboard (Just Keyboard) [Keymap keymap, RepeatInfo 25 660]
            , InputRule touchpad (Just Pointer) [Tap True, ClickMethod ClickFinger, NaturalScroll True]
            ]
        }
      [ (KeyBinding (Mod4 .|. Shift) (Keysym 0x6c), spawn "swaylock")
      , (KeyBinding Mod4 (Keysym 0x60), toggleScratchpad "term")
      , (KeyBinding Mod4 (Keysym 0x70), spawn "wmenu-run")
      , (KeyBinding (Mod4 .|. Shift) (Keysym 0x6a), windows swapDown)
      , (KeyBinding (Mod4 .|. Shift) (Keysym 0x6b), windows swapUp)
      , (KeyBinding Mod4 (Keysym 0xff09), windows focusDown)
      , (KeyBinding (Mod4 .|. Shift) (Keysym 0xff09), windows focusUp)
      , (KeyBinding (Mods 0) (Keysym 0x1008FF11), spawn "amixer -D pulse sset Master 2%-")
      , (KeyBinding (Mods 0) (Keysym 0x1008FF12), spawn "amixer -D pulse set Master toggle")
      , (KeyBinding (Mods 0) (Keysym 0x1008FF13), spawn "amixer -D pulse sset Master 2%+")
      , (KeyBinding (Mods 0) (Keysym 0x1008FF02), spawn "brightnessctl set 5%+")
      , (KeyBinding (Mods 0) (Keysym 0x1008FF03), spawn "brightnessctl set 5%-")
      ]
 where
  tiled = Tall 1 (3 / 100) (1 / 2)
  opaque r g b = BorderColor (channel r) (channel g) (channel b) maxBound
  channel byte = byte * 0x01010101
