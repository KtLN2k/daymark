<div dir="rtl">

# Daymark

רקע לוח שנה למק ולאייפון שמצייר את עצמו מחדש כל יום, והתאריך של היום מסומן בעיגול אדום כמו בעט.

[English](README.md)

<p>
  <img src="previews/mac.png" width="640" alt="Daymark במק: נובמבר 2026, לוח החודש עם 11 בעיגול, ו-11 ענק">
  <img src="previews/iphone.png" width="148" alt="Daymark במסך הנעילה של אייפון">
</p>

בצד אחד מופיעים שם החודש ולוח החודש, ובצד השני מספר החודש באותיות ענקיות. התאריך של היום מקבל עיגול אדום שנראה כאילו צויר ביד, וצורת העיגול משתנה קצת מיום ליום.

## התקנה במק

מדביקים ב-Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash
```

מה ההתקנה עושה:

- שמה את הרקע של היום בכל המסכים, כל מסך ברזולוציה שלו.
- שומרת את הרקע הנוכחי שלכם, כדי שההסרה תחזיר אותו.
- מציירת את הרקע מחדש בחצות, בכניסה למחשב ופעם ברבע שעה, למקרה שהמק ישן בחצות או שחיברתם מסך.
- שומרת תמונות למסך הנעילה של האייפון ב-iCloud Drive (פירוט בהמשך).

צריך macOS 12 ומעלה. עובד גם במקים עם שבב Apple וגם במקים עם Intel.

### אפשרויות

מוסיפים את האפשרויות אחרי `bash -s --`:

```bash
curl -fsSL https://raw.githubusercontent.com/KtLN2k/daymark/main/get.sh | bash -s -- --theme dark
```

| אפשרות | מה היא עושה |
| --- | --- |
| `--theme dark` | רקע כהה |
| `--theme auto` | בהיר או כהה לפי מצב התצוגה של macOS |
| `--week-start mon` | שבוע שמתחיל ביום שני (ברירת המחדל: ראשון) |
| `--no-iphone` | בלי תמונות לאייפון ב-iCloud Drive |

כדי לשנות אפשרות, מריצים את ההתקנה שוב עם האפשרות החדשה.

## מסך הנעילה באייפון

אפליקציה באייפון לא יכולה להחליף את הרקע לבד, אבל קיצור (Shortcut) כן יכול. בונים קיצור קטן שבוחר את התמונה של היום, ואוטומציה מריצה אותו כל לילה. מאיפה מגיעה התמונה תלוי בשאלה אם יש לכם מק:

- **עם מק שמריץ את Daymark:** המק שומר תמונת מסך נעילה לכל יום, שישה שבועות קדימה, ב-iCloud Drive בתיקייה Daymark (`2026-12-19.png`). האייפון צריך להיות מחובר לאותו Apple ID.
- **בלי מק:** הריפו הזה מפרסם את התמונות באתר שלו כל שבוע, בכתובת
  `https://ktln2k.github.io/daymark/iphone/<style>/<date>.png`.
  הסגנון הוא `light-sun`, `light-mon`, `dark-sun` או `dark-mon`: קודם בהיר או כהה, ואחר כך היום שבו השבוע מתחיל.

### לבנות את הקיצור (פעם אחת)

1. ודאו שהרקע הנוכחי של מסך הנעילה הוא מסוג **Photos**. אם לא: לחיצה ארוכה על מסך הנעילה ← `+` ← Photos ← בחרו תמונה כלשהי.
2. ב-Shortcuts צרו קיצור חדש בשם `Daymark` עם שלוש פעולות:
   1. **Format Date**: התאריך הוא *Current Date*, ב-Date Format בוחרים *Custom*, וב-Format String כותבים `yyyy-MM-dd`.
   2. משיגים את התמונה של היום, באחת מהדרכים:
      - **עם מק**: מוסיפים **Get File**, מכבים את *Show Document Picker*, ב-*Folder* בוחרים iCloud Drive ← `Daymark`, וב-*File Path* שמים את המשתנה *Formatted Date* ואחריו `.png`.
      - **בלי מק**: מוסיפים **Get Contents of URL** עם הכתובת `https://ktln2k.github.io/daymark/iphone/light-sun/`, אחריה המשתנה *Formatted Date*, ואחריו `.png`.
   3. **Set Wallpaper Photo**: התמונה מהפעולה הקודמת, על *Lock Screen*. פותחים את החץ של הפעולה ומכבים את *Show Preview* ואת *Crop to Subject*.
3. מריצים את הקיצור פעם אחת ובודקים שמסך הנעילה התחלף.

### להריץ אותו כל לילה

ב-Shortcuts ← **Automation** ← `+` ← **Time of Day** ← שעה `00:01`, *Daily* ← **Run Immediately** ← בוחרים את הקיצור `Daymark`.

## הסרה

```bash
bash ~/Library/Application\ Support/Daymark/uninstall.sh
```

ההסרה מחזירה את הרקע הקודם ומוחקת את כל מה ש-Daymark הוסיף, כולל התיקייה ב-iCloud Drive. באייפון צריך למחוק ידנית את הקיצור ואת האוטומציה.

## הערות

- אם יש לכם כמה Spaces והרקע השתנה רק באחד מהם, הדליקו את *Show on all Spaces* ב-System Settings ← Wallpaper.
- כש-Daymark מותקן, הוא מחזיר את לוח השנה תוך רבע שעה גם אם בוחרים רקע אחר. כדי להפסיק, צריך להסיר אותו.
- אם macOS שואל אם Daymark יכול לגשת ל-iCloud Drive, אשרו. בלי זה המק לא יכול לשמור את התמונות לאייפון.
- הלוג נמצא ב-`~/Library/Application Support/Daymark/daymark.log`.

## בנייה מהקוד

הפרטים הטכניים (בנייה, יצירת תמונה לתאריך מסוים, מבנה הקבצים) נמצאים ב-[README באנגלית](README.md#build-from-source).

## רישיון

[MIT](LICENSE)

</div>
