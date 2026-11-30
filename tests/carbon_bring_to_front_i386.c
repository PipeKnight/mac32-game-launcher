typedef struct { short top, left, bottom, right; } Rect;
typedef void *WindowRef;

extern int CreateNewWindow(unsigned int, unsigned int, const Rect *, WindowRef *);
extern void DisposeWindow(WindowRef);
extern void ShowWindow(WindowRef);
extern void HideWindow(WindowRef);
extern void BringToFront(WindowRef);
extern WindowRef GetNextWindow(WindowRef);
extern unsigned char IsWindowVisible(WindowRef);

int main(void)
{
	const Rect bounds = {100, 100, 180, 260};
	WindowRef splash = 0, game = 0;
	if (CreateNewWindow(6, 0, &bounds, &splash) ||
	    CreateNewWindow(6, 0, &bounds, &game))
		return 1;
	ShowWindow(splash);
	ShowWindow(game);
	HideWindow(splash);
	BringToFront(splash);
	if (IsWindowVisible(splash) || !IsWindowVisible(game))
		return 2;
	if (GetNextWindow(splash) != game)
		return 3;
	ShowWindow(splash);
	BringToFront(game);
	if (!IsWindowVisible(splash) || !IsWindowVisible(game) ||
	    GetNextWindow(game) != splash)
		return 4;
	DisposeWindow(game);
	DisposeWindow(splash);
	return 0;
}
