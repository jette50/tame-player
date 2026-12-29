set -x
S=$1
cd "$GITHUB_WORKSPACE"; mkdir -p /tmp/intro
# the test machine has no PipeWire running, and its library can lock up looking for it: leave it out
echo 'void* pw_thread_loop_new(const char* n, const void* p){return 0;}' > /tmp/nopw.c; gcc -shared -fPIC -o /tmp/nopw.so /tmp/nopw.c
APP=./build/linux/x64/profile/bundle/tame_player
place(){ W=$(xdotool search --onlyvisible --class tame | tail -1); xdotool windowmove $W 0 0; xdotool windowsize $W 1920 1080; sleep $1; xdotool windowmove $W 0 0; xdotool windowfocus $W; sleep 1; }
shot(){ sleep ${2:-1.5}; import -window root -crop 1920x1080+1+20 +repage /tmp/shots/$1.png; }
k(){ local x; for x in $@; do xdotool key $x; sleep .35; done; }
n(){ local x; for x in $(seq $1); do xdotool key $2; sleep .22; done; }
hold(){ xdotool keydown $1; sleep 1; xdotool keyup $1; sleep .5; }
menu(){ xdotool key m; sleep .8; }
# the intro, frame by frame
LD_PRELOAD=/tmp/nopw.so $APP > /tmp/shots/app-intro.log 2>&1 & 
sleep 1.2; for i in $(seq -w 1 34); do import -window root -resize 640x /tmp/intro/$i.png; sleep .12; done
montage /tmp/intro/*.png -tile 5x -geometry +3+3 /tmp/shots/00-intro.png; pkill tame_player; sleep 1

LD_PRELOAD=/tmp/nopw.so $APP > /tmp/shots/app-$S.log 2>&1 &
sleep 14; place 3
wheel(){ xdotool key --repeat $2 --delay 70 $1; sleep .8; }
shot 01-guide
menu; n 8 Up; shot 95-menu; k Return; for i in $(seq -w 0 17); do shot 96-long-$i .5; k Down; done; menu; n 20 Up; k Escape; montage /tmp/shots/96-long-*.png -resize 640x -tile 3x -geometry +3+3 /tmp/shots/97-long.png; [ -f check/QUICK ] && { pkill tame_player; exit 0; }
hold Right; shot 02-hold-right; k BackSpace
wheel Right 12; shot 03-wheel-right; k BackSpace
k Right Right Right; shot 04-taps-right
k Escape; k f; shot 05-toast .6; k f; sleep 1; k Escape; shot 06-exit 1; k Escape
# flipping fast in full screen: 60 presses, then one at a time
k Return; sleep 1; for x in $(seq 60); do xdotool key Down; sleep .06; done; shot 07-flip 3; for x in $(seq 14); do xdotool key Up; sleep .5; done; shot 08-flip2 3; pgrep tame_player >> /tmp/shots/alive.log || echo DEAD-after-flip >> /tmp/shots/alive.log
(date; pactl info | head -20; timeout 4 pactl list short sink-inputs; grep -E 'VmRSS|Threads' /proc/$(pgrep -x tame_player | head -1)/status) >> /tmp/shots/alive.log 2>&1
k Right; shot 09-info 1.5; k Return; shot 09b-buttons .8; k Escape; shot 09c-name .8
k Left; shot 10-shelf 2; k Down; shot 12-shelf-fav 2; k Down; k Right; k Return; shot 15-picked 2; k Escape; shot 18-guide 1
n 6 Down; shot 18b-scrolled 1; k Escape; shot 18c-my-channel 1
# the side menu: scrolling fast, around the end
menu; (xdotool key --repeat 60 --delay 45 Down &); sleep .4; for i in $(seq -w 1 24); do import -window root -crop 760x1080+1+20 +repage -resize 380x /tmp/intro/m$i.png; done; montage /tmp/intro/m*.png -tile 8x -geometry +3+3 /tmp/shots/19-side-fast.png; sleep 2; shot 19b-side 1; k Escape; shot 19c-back 1
# search
k s; shot 1a-ask 1; k Down Return; sleep 1; xdotool type --delay 60 'w r a l'; shot 1b-wral 1; k Return; shot 1c-wral-full 4; k Escape; shot 1d-wral-guide 1
k s; k Down Return; sleep 1; xdotool type --delay 60 'a and e'; shot 1e-ae 1; k Escape; k s; k Down Return; sleep 1; xdotool type --delay 60 'hbo two'; shot 1f-hbo 1; k Escape; k s; k Down Return; sleep 1; xdotool type --delay 60 'music'; k Return; shot 1g-list 1; k Down Down Return; shot 1h-picked 4; k Escape
# settings
hold Right; k Return; sleep .4; shot 20-settings; k Down; k Return; shot 20b-pick; k Escape; k Down; k Return; shot 21-fav-groups; n 1 Down; k Return; shot 22-many; k Down Down Return; shot 23-many-on .5; k Escape Escape; k Down; k Return; shot 24-order; k Down; k Return; k Down Down; k Return; shot 24b-order .5; k Escape
n 4 Up; shot 24c-end; k Return; shot 24d-advanced; n 5 Down; shot 24e-adv2; n 3 Down; shot 24e2; n 4 Down; shot 24e3; k Escape; n 5 Up; shot 24f; k Return; shot 24g-backup 1; k Down; k Return; shot 24h-restore 1; k Escape; sleep .5; shot 24i-menu; k Return; sleep .4; k Up Up; k Return; shot 24j-crash 1; k Escape; k Escape; k Down Down; k Return; hold Right; shot 25-remote; k Left; shot 26-left 1; k Escape; shot 26a-back 1; sleep 1.2; xdotool key Escape; sleep .25; xdotool key Escape; sleep .5; k Up; k Return; shot 26b-search 1; k Escape; shot 26c-back 1; k Escape
menu; shot 27-menu; k Down; k Return; sleep 1; hold Return; shot 28-fav-bar; k Escape; shot 28b-favs
hold Return; shot 29-options; k BackSpace; sleep .5
# multiview
n 40 Page_Up; k Return; sleep 2; hold Return; k Left Left; shot 60-bar 1; n 7 Left; for x in 1 2 3 4 5 6 7 8; do :; done; k BackSpace; sleep .5
stuck(){ import -window root /tmp/z1.png; sleep 2; import -window root /tmp/z2.png; if cmp -s /tmp/z1.png /tmp/z2.png; then echo "FROZEN $1" >> /tmp/shots/alive.log; sudo gdb -p $(pgrep -x tame_player | head -1) -batch -ex "set pagination off" -ex "thread apply all bt 25" > /tmp/shots/frozen-$1.log 2>&1; else echo "MOVING $1" >> /tmp/shots/alive.log; fi; }
snd(){ (echo "== $1"; pactl list sink-inputs | grep -E "Sink Input|Mute|media.name") >> /tmp/shots/sound.log; }
k Return; sleep .5; hold Return; k Down Down Down Down Down; shot 60b-options 1; k Return; shot 61-multi 3; snd one
k Down Down Return; sleep .5; k Down Return; shot 62-two 5; snd two-new-on; k Right; k Left; sleep .5; snd moved-left; shot 63-left 1; k Return; shot 64-menu 1; k Return; sleep 1; shot 64b-groups 1; k Down Down; k Return; shot 64c-group 1; k Down Down; k Return; shot 65-three 6; snd three
k Return Return; sleep 1; k Up; k Return; shot 65b-ask 1; k Down Return; sleep 1; xdotool type --delay 60 'music 1'; shot 65c-typed 1; k Return; shot 65d-list 1; k Down; k Return; shot 66-four 7; snd four; stuck four
k Return Right Right Return; shot 67-bigger 2; k Return Right Right Right Return; shot 68-full 2; k Escape; shot 69-back 1
for c in $(seq 16); do k Return Right Return; sleep .6; n $(( 2 + c % 4 )) Down; k Return; sleep .5; n $c Down; k Return; sleep 3; done; shot 69b-changed 3
stuck changed
pgrep tame_player >> /tmp/shots/alive.log || echo DEAD-after-change >> /tmp/shots/alive.log
k Escape; shot 6a-leave 1; k Right Return; for i in 1 2 3 4 5 6; do import -window root -resize 640x /tmp/intro/l$i.png; done; montage /tmp/intro/l*.png -tile 3x -geometry +3+3 /tmp/shots/6ab-leaving.png; shot 6b-left 5; snd left; k Escape; k Escape; sleep 1
(date; pactl info | head -3; grep -E 'VmRSS|Threads' /proc/$(pgrep -x tame_player | head -1)/status) >> /tmp/shots/alive.log 2>&1
pkill tame_player; pulseaudio -k; sleep 1; pulseaudio --start --exit-idle-time=-1; pactl load-module module-null-sink sink_name=n; pactl set-default-sink n; LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 16; place 1
# movies, shows, apps
menu; n 3 Up; k Return; shot 30-movies 6; k Right Right; shot 31-movies-right 2; k Up; k Left; k Return; shot 33-drop 1; k Escape; k Right; k Return; sleep .5; xdotool type --delay 90 harbor; shot 34-search 2; k Down; shot 35-results 1; k Return; shot 36-detail 3; k Return; sleep 5; k Down; shot 37-movie 1.5; n 5 Right; shot 38-skip .3; sleep 27; n 2 Left; shot 38c-rewind .3; sleep 1; k Escape; shot 38b-title .5; sleep 5; k Up; k Escape Escape; shot 39-left 1
pkill tame_player; sleep 1; LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 & 
sleep 14; place 1; menu; n 2 Up; k Return; shot 40-shows 6; k Return; shot 41-show 3; k Down; k Down; shot 42-episodes 1; k Return; sleep 5; n 17 Right; shot 43-episode 5; shot 44-next 7; shot 45-after 9; k Escape; sleep 1; k Escape; k Escape; k Escape; k Escape; sleep 1
pkill tame_player; sleep 1; LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 14; place 1; menu; k Up; k Return; shot 50-apps 2; k Right; shot 51-apps2 1; k Return; shot 51b-ask 1; k Escape
k Escape Escape; hold Right; shot 52-quick; k Down Down Down; shot 52b-surprise; k Return; shot 52c-surprised 4
k Escape; sleep .5
th(){ hold Right; k Return; sleep .4; k Down; k Return; sleep .4; k Down; k Return; sleep .4; k Escape Escape Escape; sleep 1; shot 53-$1-guide 1; menu; shot 53-$1-menu; k Escape; hold Right; k Return; sleep .5; shot 53-$1-settings; k Escape Escape; }
for t in charcoal sapphire slate dusk twilight; do th $t; done
grep 'tame: hear' /tmp/shots/app-$S.log > /tmp/shots/hear.log; grep 'tame: frame ' /tmp/shots/app-$S.log > /tmp/shots/framepics.log; grep -n -i -A8 "exception\|RenderFlex\|overflowed" /tmp/shots/app-$S.log | head -80 > /tmp/shots/errors.log
pkill tame_player; sleep 1

LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 14; place 1; shot 80-line 1; hold Left; shot 81-hold-left 1; k Escape; sleep .5; k Left Left Left; shot 81b-left-menu 1; k Escape; sleep .5; k Down Down Return; shot 82-getting-back 3; k Return; shot 83-back-full 8; shot 84-off 75; k Escape; k Up Up Return; sleep 3; hold Right; k Return; sleep .6; k Up Up; k Return; shot 24j-crash 1; k Escape Escape Escape; sleep .5
for i in $(seq -w 1 10); do hold Right; k Return; sleep .3; k Down Return; sleep .3; k Down Return; sleep .3; [ $i = 04 ] && shot 7$i-panel .5; k Escape Escape Escape; sleep .5; shot 7$i 1; done
pkill tame_player

# reminders: the question, the message, the card on the guide, over a movie, and in multiview
LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 14; place 1; hold Return; k Right Right Return; shot 90-already 1; k Escape; k Right; hold Return; shot 91-later-bar 1; k Right Right Return; shot 92-ask 1; k Down Return; shot 93-set 1; shot 94-card 14; shot 95-switched 22
k Escape; sleep 1; k Right Right; hold Return; k Right Right Return; sleep .5; k Return; sleep .5; k Escape; menu; n 3 Up; k Return; sleep 2; for i in 1 2 3 4 5 6; do sleep 3; import -window root -resize 640x /tmp/intro/r$i.png; done; montage /tmp/intro/r*.png -tile 3x -geometry +3+3 /tmp/shots/96-over-movie.png; sleep 8; shot 97-from-movie 6
pkill tame_player; sleep 1; TAME_OPEN=full LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 5; for i in $(seq -w 1 40); do import -window root -resize 480x /tmp/intro/b$i.png; done; montage /tmp/intro/b*.png -tile 8x -geometry +3+3 /tmp/shots/98a-start-frames.png; sleep 6; place 1; shot 98-back-in-full 1; k Escape; sleep 1
# moving a favorite, hiding a playlist
menu; k Down Return; sleep .6; hold Return; k Right; shot 9a-fav-on 1; n 5 Right; shot 9a2 .5; k Return; sleep .6; shot 9b-moving 1; k Down; shot 9c-moved 1; k Return; shot 9d-done .8; menu; k Down Down Down; hold Return; shot 9e-hide 1; k Escape; k Escape
# text sizes
siz(){ hold Right; k Return; sleep .4; k Return; sleep .4; k $1; k Return; k Escape Escape Escape; sleep 3; shot $2 1; }
siz Up 99a-medium; siz Up 99b-small; siz "Down Down Down" 99c-xl
# matching the voices, in full screen
k Return Return; sleep 2; hold Return; sleep .5; k Down; k Return Return; shot 9f-voices 1; k Down Return; shot 9g-sleep 1; k Escape; shot 9h-sleep-card 28; sleep 40; shot 9i-dark 1; k Down; shot 9j-awake 8; k Escape; sleep 1
# the provider's own offline clip: after the second one Tame's screen has to stay
n 40 Page_Up; n 5 Down; k Return Return; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do sleep 3; import -window root -resize 480x /tmp/intro/o$(printf %02d $i).png; done; montage /tmp/intro/o*.png -tile 5x -geometry +3+3 /tmp/shots/85-offline-clip.png; k Up; shot 85b-osd .6; k Escape
# up and down in the side menu: every press has to count
menu; m0=$(grep -c 'tame: menu' /tmp/shots/app-$S.log); for x in $(seq 12); do xdotool key Down; sleep .09; done; for x in $(seq 5); do xdotool key Up; sleep .12; done; for x in $(seq 6); do xdotool key Down; sleep .4; xdotool key Up; sleep .4; done; sleep 1; m1=$(grep -c 'tame: menu' /tmp/shots/app-$S.log); echo "PRESSES sent=29 counted=$((m1-m0))" >> /tmp/shots/alive.log; k Escape
# the provider is down, then comes back by itself
pkill tame_player; sleep 1; pkill -f check/server.py; sleep 1
LD_PRELOAD=/tmp/nopw.so $APP >> /tmp/shots/app-$S.log 2>&1 &
sleep 22; place 1; shot 87-down 1; (python3 check/server.py > /tmp/srv2.log 2>&1 &) ; sleep 32; shot 88-back 1
stuck down
# does starting up ever get stuck?
for i in $(seq 14); do pkill tame_player; sleep 1; LD_PRELOAD=/tmp/nopw.so $APP > /tmp/shots/app-start.log 2>&1 & sleep 13; import -window root -resize 480x /tmp/intro/z$(printf %02d $i).png; c=$(identify -format '%k' /tmp/intro/z$(printf %02d $i).png); echo "start $i colors=$c" >> /tmp/shots/alive.log; if [ "$c" -lt 600 ]; then stuck start-$i; cp /tmp/shots/app-start.log /tmp/shots/stuck-$i.log; fi; done; montage /tmp/intro/z*.png -tile 5x -geometry +3+3 /tmp/shots/89-starts.png
grep -n -i -A8 "exception\|RenderFlex\|overflowed" /tmp/shots/app-$S.log | head -120 > /tmp/shots/errors.log
pkill tame_player
