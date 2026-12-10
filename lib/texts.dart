/// Interface texts (Hebrew) and default sections.
library;

const appName = 'קניות לבית';
const appVersion = '1.6.3';

/// Sections created at the start (fixed ids, so no duplicates between
/// devices; all can be renamed). (id, name, icon)
const defaultSections = <(String, String, String)>[
  ('shop_sec_food', 'מזון ומכולת', 'food'),
  ('shop_sec_clean', 'ניקיון', 'clean'),
  ('shop_sec_hygiene', 'היגיינה וטיפוח', 'hygiene'),
  ('shop_sec_electric', 'מוצרי חשמל', 'electric'),
  ('shop_sec_clothes', 'ביגוד', 'clothes'),
  ('shop_sec_home', 'כלי בית ומטבח', 'home'),
  ('shop_sec_other', 'שונות', 'other'),
];

/// Possible icons for a section (key stored in Firestore).
const sectionIcons = ['food', 'clean', 'hygiene', 'electric', 'clothes', 'home', 'baby', 'pet', 'garden', 'tools',
  'gift', 'pharmacy', 'other'];

/// Name of the budget category that receives purchases by default.
const budgetShoppingName = 'קניות';
/// Original id of "קניות" in the budget app.
const budgetShoppingDefaultId = 'def_exp_05';

const months = <int, String>{
  1: 'ינואר', 2: 'פברואר', 3: 'מרץ', 4: 'אפריל', 5: 'מאי', 6: 'יוני',
  7: 'יולי', 8: 'אוגוסט', 9: 'ספטמבר', 10: 'אוקטובר', 11: 'נובמבר', 12: 'דצמבר',
};

const kTexts = <String, String>{
  // synchronisation
  's_local': 'ללא סנכרון',
  's_ok': 'מסונכרן',
  's_syncing': 'מסנכרן…',
  's_pending': 'שינויים ממתינים לשליחה',
  's_offline': 'אין חיבור לאינטרנט – השינויים יישלחו כשהחיבור יחזור',
  's_denied': 'אין הרשאה: יש לאשר את כתובת הדוא״ל, או שהכתובת אינה מורשית',
  's_error': 'שגיאת סנכרון',
  's_last': 'סנכרון אחרון: ',
  'm_logout': 'יציאה מהחשבון',
  // sign-in
  'l_title': 'כניסה',
  'l_email': 'כתובת דוא״ל',
  'l_password': 'סיסמה',
  'l_signin': 'כניסה',
  'l_signup': 'יצירת חשבון',
  'l_forgot': 'שכחתי סיסמה',
  'l_intro': 'יש להיכנס עם אותה כתובת דוא״ל ואותה סיסמה של אפליקציית התקציב.',
  'l_not_allowed': 'הכתובת הזאת אינה מורשית.',
  'l_reset_sent': 'נשלח דוא״ל לאיפוס הסיסמה.',
  'l_verify_title': 'אישור כתובת הדוא״ל',
  'l_verify_text': 'נשלח דוא״ל לאישור הכתובת {e}.\nיש ללחוץ על הקישור שבו (כדאי לבדוק גם בתיקיית הספאם), ואז ללחוץ כאן על «אישרתי».',
  'l_verified': 'אישרתי',
  'l_resend': 'שליחה מחדש',
  'l_still_not': 'הכתובת עדיין לא אושרה. יש ללחוץ על הקישור בדוא״ל.',
  'l_sent': 'הדוא״ל נשלח שוב.',
  'e_credentials': 'כתובת או סיסמה שגויה.',
  'e_exists': 'כבר קיים חשבון עם הכתובת הזאת. יש לבחור «כניסה».',
  'e_weak': 'הסיסמה קצרה מדי (לפחות 6 תווים).',
  'e_many': 'יותר מדי ניסיונות. יש לנסות שוב בעוד כמה דקות.',
  'e_network': 'אין חיבור לאינטרנט.',
  'e_unknown': 'אירעה שגיאה: ',
  // general
  'ok': 'אישור', 'cancel': 'ביטול', 'yes': 'כן', 'no': 'לא', 'close': 'סגירה', 'save': 'שמירה',
  'invalid': 'סכום לא תקין',
  'undo': 'ביטול',
  // navigation and menu
  'nav_list': 'רשימת קניות',
  'nav_bought': 'נקנו',
  'nav_history': 'היסטוריה',
  'hi_note': 'כל קנייה שסומנה נשמרת כאן, גם אחרי «להחזיר לרשימה».',
  'hi_empty': 'עדיין אין קניות בהיסטוריה',
  'hi_none': 'לא נמצאו קניות',
  'hi_search': 'חיפוש לפי מוצר או חנות',
  'hi_delete': 'מחיקה מההיסטוריה',
  'hi_delete_q': 'למחוק את «{n}» מההיסטוריה? התקציב לא ישתנה.',
  'hi_deleted': 'נמחק מההיסטוריה',
  'm_sections': 'שינוי שמות ועריכת מדורים',
  'm_theme_dark': 'מצב כהה',
  'm_theme_light': 'מצב בהיר',
  'm_version': 'גרסה',
  // list
  'li_section_empty': 'אין מוצרים במדור הזה',
  'li_no_sections': 'אין מדורים עדיין.',
  'li_section_add': 'הוספה למדור',
  'p_add': 'הוספת מוצר',
  'p_edit': 'עריכת מוצר',
  'p_name': 'שם המוצר',
  'p_section': 'מדור',
  'p_qty': 'כמות',
  'p_note': 'הערה',
  'p_delete': 'מחיקה',
  'p_name_empty': 'יש להזין שם מוצר',
  'p_deleted': 'המוצר נמחק',
  'p_no_sections': 'אין מדורים. יש להוסיף מדור בניהול מדורים.',
  // "נקנה"
  'bt_title': 'נקנה',
  'bt_store': 'חנות (לא חובה)',
  'bt_price': 'מחיר כולל (₪) – לא חובה',
  'bt_date': 'תאריך הקנייה',
  'bt_ok': 'אישור',
  'bt_store_hint': 'אם יש בתקציב קטגוריה בשם החנות (למשל «אושר עד»), הקנייה תירשם בה. אחרת – בקטגוריה של המדור.',
  'bt_goes': 'יירשם בתקציב בקטגוריה «{c}» (רק אם הוזן מחיר)',
  'bt_nobudget': 'המדור הזה לא נשלח לתקציב',
  'bt_done': 'נקנה: {n}',
  // נקנו
  'bo_note': 'מוצרים שסומנו כנקנו נשארים כאן. «להחזיר לרשימה» מחזיר מוצר לרשימה לקנייה הבאה. ההוצאות נשארות בתקציב.',
  'bo_empty': 'עוד לא נקנה כלום.\nמוצרים שתסמנו כנקנו יופיעו כאן.',
  'bo_restore': 'להחזיר לרשימה',
  'bo_restored': 'הוחזר לרשימה: {n}',
  'bo_edit': 'עריכת חנות, מחיר ותאריך',
  'bo_delete': 'מחיקה לצמיתות',
  'bo_in_budget': 'בתקציב: {c}',
  'bo_not_budget': 'לא נשלח לתקציב',
  'bo_edit_title': 'עריכת קנייה',
  // images
  'ph_title': 'תמונה',
  'ph_none': 'אין תמונה',
  'ph_camera': 'צילום',
  'ph_gallery': 'מהגלריה',
  'ph_remove': 'הסרת התמונה',
  'ph_error': 'לא ניתן לקבל את התמונה',
  // sections
  'sec_title': 'ניהול מדורים',
  'sec_hint': 'אפשר לשנות את שמות המדורים בחופשיות, והמוצרים לא יושפעו. גררו בידית כדי לשנות את הסדר.',
  'sec_rename': 'שינוי שם',
  'sec_icon': 'שינוי סמל',
  'sec_budget': 'קטגוריה בתקציב',
  'sec_delete': 'מחיקת מדור',
  'sec_add': 'הוספת מדור',
  'sec_name': 'שם המדור',
  'sec_empty': 'יש להזין שם.',
  'sec_exists': 'כבר קיים מדור בשם הזה.',
  'sec_last': 'אי אפשר למחוק את המדור האחרון.',
  'sec_delete_empty': 'למחוק את המדור «{n}»?',
  'sec_delete_has': 'במדור «{n}» יש {c} מוצרים. מה לעשות בהם?',
  'sec_move': 'להעביר למדור אחר',
  'sec_del_all': 'למחוק אותם',
  'sec_budget_title': 'לאן נרשמות הקניות של המדור «{n}»?',
  // receipt (photo)
  'rc_tooltip': 'צילום קבלה',
  'rc_title': 'צילום קבלה',
  'rc_review_title': 'בדיקת הקבלה',
  'rc_hint_parts': 'קבלה ארוכה? אפשר לצלם כמה חלקים של אותה קבלה, לפי הסדר.',
  'rc_hint_crop': 'אפשר לחתוך את החלק התחתון (פרטי כרטיס האשראי) לפני השליחה',
  'rc_photo_n': 'תמונה {n}',
  'rc_up': 'הזזה למעלה',
  'rc_down': 'הזזה למטה',
  'rc_cut_top': 'חיתוך מלמעלה',
  'rc_cut_bottom': 'חיתוך מלמטה',
  'rc_read': 'קריאת הקבלה',
  'rc_reading': 'קורא את הקבלה… (עד דקה)',
  'rc_err_title': 'לא הצלחתי לקרוא את הקבלה',
  'rc_err_quota': 'המכסה היומית החינמית נגמרה. אפשר לנסות שוב מאוחר יותר, או להוסיף את המוצרים ידנית.',
  'rc_err_network': 'אין חיבור לאינטרנט, או שהשרת לא הגיב. בדקו את החיבור ונסו שוב.',
  'rc_err_key': 'מפתח השירות חסר או לא תקין. אפשר להוסיף את המוצרים ידנית.',
  'rc_err_busy': 'השירות עמוס כרגע. נסו שוב בעוד כמה דקות.',
  'rc_err_unreadable': 'לא הצלחתי לקרוא את הקבלה. נסו לצלם שוב תמונה ברורה, ישרה ושטוחה.',
  'rc_back_confirm': 'לחזור לתמונות? השינויים בקבלה לא יישמרו.',
  'rc_store': 'חנות',
  'rc_store_required': 'יש להזין שם חנות',
  'rc_store_unknown': 'שם החנות לא זוהה בקבלה – אפשר לבחור חנות מהרשימה או להקליד שם.',
  'rc_lines': 'מוצרים',
  'rc_name': 'שם המוצר',
  'rc_qty': 'כמות',
  'rc_price': 'מחיר',
  'rc_check': 'כדאי לבדוק',
  'ai_why': 'למה?',
  'ai_why_generic': 'הבינה המלאכותית לא בטוחה בשם או במדור של המוצר. כדאי לבדוק ולתקן אם צריך.',
  'ai_tip_product': 'אפשר לתקן את השם, לבחור מדור אחר, או לצלם שוב מקרוב אם התווית לא קריאה.',
  'ai_tip_receipt': 'אפשר לתקן את השם, את המחיר או את המדור.',
  'rc_delete_line': 'מחיקת שורה',
  'rc_add_line': 'הוספת שורה',
  'rc_from_list': 'מהרשימה: {n}',
  'rc_unlink': 'ניתוק מהרשימה',
  'rc_summary': 'סיכום',
  'rc_sum_lines': 'סכום השורות',
  'rc_total_read': 'סכום שנקרא בקבלה',
  'rc_differs': 'הסכום שונה מהקבלה (הפרש {d}) – כדאי לבדוק את השורות',
  'rc_to_budget': 'לאן זה נרשם בתקציב',
  'rc_no_budget': 'לא נשלח לתקציב',
  'rc_no_lines': 'אין שורות לשמירה',
  'rc_saved': 'הקבלה נשמרה ({n} מוצרים)',
  // budget
  'b_previous': 'סכום שהוזן לפני הקניות מהאפליקציה',
  'b_none': 'לא לשלוח לתקציב',
  'b_default': 'ברירת מחדל ({c})',
  'b_missing': 'הקטגוריה «קניות» לא נמצאה בתקציב',
  // list from photo
  'pl_tooltip': 'רשימה מצילום',
  'pl_title': 'רשימה מצילום',
  'pl_review_title': 'המוצרים שזוהו',
  'pl_hint': 'צלמו את המוצרים שצריך לקנות – אפשר כמה מוצרים בתמונה אחת',
  'pl_reading': 'מזהה את המוצרים…',
  'pl_none': 'לא מצאתי מוצרים בתמונה. נסו לצלם מקרוב יותר, באור טוב.',
  'pl_more': 'צילום נוסף',
  'pl_add': 'להוסיף',
  'pl_already': 'כבר ברשימה',
  'pl_confirm': 'הוספה לרשימה ({n})',
  'pl_added': 'נוספו {n} מוצרים לרשימה',
  'pl_back_confirm': 'לחזור אחורה? המוצרים שזוהו לא יתווספו.',
};

String t(String key, [Map<String, String> args = const {}]) {
  var s = kTexts[key] ?? key;
  args.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}
