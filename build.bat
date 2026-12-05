@echo off
cd /d "%~dp0"
python -m pip install pyinstaller || goto failed
python -m PyInstaller --noconfirm --clean --onefile --windowed --name LuckyNumberArcade --icon icon.ico --add-data "menu_bg.png;." main.py || goto failed
echo.
echo Done! Your game is dist\LuckyNumberArcade.exe
pause
exit /b 0
:failed
echo.
echo Build failed. Take a screenshot of the messages above.
pause
exit /b 1
