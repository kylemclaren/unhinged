"""When everything happens in the 30-second cut, in frames at 30 fps. Shared by scene.py
(the picture) and audio/sfx.py (the sound), so the two cannot drift apart."""
FPS = 30
LAST = 900

# FIG. 1: the prior art.
B_PRIOR = (1, 90)          # the crab types inside the laptop the lay figure is carrying
B_HOP = (90, 106)          # it jumps out, growing to FIG. 2's scale
B_ARRIVE = (106, 150)      # scuttles along the desk and forward to the 3D laptop
B_TAP = (152, 172)         # presents it: a little hop

# FIG. 2: at the screen, then the menu bar.
B_ONTO = (178, 194)        # hops onto the keyboard as the camera swings round to the screen
TERM_STEPS = (194, 210, 228, 246, 262, 280)   # the Claude Code session, one more line each time
B_OFF = (300, 316)         # hops back down, as the camera swings back
DETAIL_OPEN = (334, 360)   # Detail A opens into the menu bar and the Unhinged popover
ANTICIPATE = (394, 404)
CLOSE = (404, 436)         # the lid shuts; the popover's gauge falls with it
SETTLE = (436, 446)
AWAY = (440, 740)          # the spinner turns (Detail A and the menu bar) between these
POP_AWAY = 452             # the popover reads "Working in the cloud"
CAP2 = (452, 468)          # FIG. 2's caption is written
DETAIL_CLOSE = (470, 488)  # the popover folds back into Detail A
B_MOUNT = (472, 486)       # onto the shut lid; its work comes out to meet it
B_CROSS = (486, 514)
B_DOWN = (514, 544)        # down to the desk and back across to the sheet
B_RAMP = (544, 566)        # up the dashed route
B_SHELF = (566, 580)

# FIG. 3: the sandbox.
B_WORK = (580, 650)
TICKS = (596, 612, 628)

# The return.
B_BACK = (650, 726)        # down the route, forward to the laptop, wait, hop onto the keyboard
DETAIL_REOPEN = (676, 696) # the popover opens again
REOPEN = (692, 720)        # the lid opens; the popover reads "Bringing the work back…"
RESETTLE = (720, 730)
POP_HOME = 740             # back to "Ready for liftoff"
DETAIL_FOLD = (750, 768)   # folded away again as the camera swings to the screen
TERM_DONE = 726            # the screen shows the finished session

# The end card.
CAP4_AT = 812
BOW = (834, 846)
LOGO = (852, 880)          # in on the Unhinged icon, which is the last thing on screen
