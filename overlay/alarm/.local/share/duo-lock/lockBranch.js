.pragma library

function isBottomScreen(screenName, width, height) {
    if (screenName)
        return screenName === "DP-1";
    return width > height;
}
