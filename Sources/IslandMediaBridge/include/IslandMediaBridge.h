#pragma once

/// Streams MediaRemote Now Playing state to stdout as JSON lines and reads commands from stdin.
/// Never returns while stdin stays open; exits the process when it closes.
void IslandMediaStream(void);
