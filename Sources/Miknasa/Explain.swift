import Foundation

// Every explanation in the app. Pages show only a short line; the rest opens on request.
extension Bucket {
  var short: (String, String) {
    switch self {
    case .apps: ("Apps make these again when needed", "تنشئها التطبيقات من جديد عند الحاجة")
    case .browsers: ("Bookmarks and passwords stay", "المفضلة وكلمات المرور تبقى كما هي")
    case .logs: ("Records of app problems", "سجلات أعطال التطبيقات")
    case .developer: ("Xcode and npm may download these again", "قد تعيد Xcode وnpm تنزيلها")
    case .installers: ("Keep any you may need again", "احتفظ بما قد تحتاج إليه مرة أخرى")
    case .leftovers: ("May hold settings of an app you removed", "قد تحوي إعدادات تطبيق حذفته")
    case .other: ("Look before you choose", "اطّلع عليها قبل الاختيار")
    }
  }
  private var what: (String, String) {
    switch self {
    case .apps:
      (
        "Copies apps keep so they open and load faster.",
        "نسخ تحتفظ بها التطبيقات لتفتح وتحمّل أسرع."
      )
    case .browsers:
      (
        "Images and page parts saved from websites you visited.",
        "صور وأجزاء صفحات محفوظة من مواقع زرتها."
      )
    case .logs:
      (
        "Text files where apps note what happened, mostly after an error.",
        "ملفات نصية تدوّن فيها التطبيقات ما حدث، غالبًا بعد خطأ."
      )
    case .developer:
      (
        "Build results and downloaded packages of programming tools.",
        "نتائج بناء وحزم منزّلة لأدوات البرمجة."
      )
    case .installers:
      (
        "DMG and PKG files in Downloads, older than 30 days. The installed app does not need them.",
        "ملفات DMG وPKG في التنزيلات عمرها أكثر من ٣٠ يومًا. التطبيق المثبّت لا يحتاج إليها."
      )
    case .leftovers:
      (
        "Files that belonged to apps no longer on this Mac.",
        "ملفات تخص تطبيقات لم تعد على هذا الجهاز."
      )
    case .other:
      (
        "Small items that fit no other group, such as saved window positions.",
        "عناصر صغيرة لا تناسب فئة أخرى، مثل مواضع النوافذ المحفوظة."
      )
    }
  }
  @MainActor func explain(_ m: Model) -> Explanation {
    Explanation(
      title: m.l(title.0, title.1),
      lines: [
        .init(
          symbol: "doc.text.magnifyingglass", title: m.l("What it is", "ما هي"),
          text: m.l(what.0, what.1)),
        .init(
          symbol: "sparkles", title: m.l("If you clean it", "إذا نظّفتها"),
          text: m.l(explanation.0, explanation.1)),
        .init(
          symbol: "arrow.uturn.backward", title: m.l("If you change your mind", "إذا غيّرت رأيك"),
          text: m.l(
            "Put it back from the Trash, until you empty it.",
            "استرجعها من السلة ما لم تُفرغها.")),
      ])
  }
}

extension Page {
  @MainActor func guide(_ m: Model) -> Explanation {
    func line(_ symbol: String, _ title: (String, String), _ text: (String, String))
      -> Explanation.Line
    {
      .init(symbol: symbol, title: m.l(title.0, title.1), text: m.l(text.0, text.1))
    }
    let lines: [Explanation.Line] =
      switch self {
      case .clean:
        [
          line(
            "magnifyingglass", ("1. Scan", "١. افحص"),
            (
              "Looks for temporary files, logs and old installers. Nothing changes.",
              "يبحث عن الملفات المؤقتة والسجلات وملفات التثبيت القديمة. لا يتغير شيء."
            )),
          line(
            "checklist", ("2. Choose", "٢. اختر"),
            (
              "Take the recommended group with one press, or open any group and pick files.",
              "خذ المجموعة الموصى بها بضغطة واحدة، أو افتح أي فئة واختر ملفاتها."
            )),
          line(
            "trash", ("3. Clean", "٣. نظّف"),
            (
              "Files go to the Trash. The space returns when you empty it.",
              "تنتقل الملفات إلى السلة. تعود المساحة عند إفراغها."
            )),
          line(
            "clock", ("Take your time", "خذ وقتك"),
            (
              "The list waits here for a week, even if you quit.",
              "تبقى القائمة هنا أسبوعًا، حتى لو أغلقت التطبيق."
            )),
        ]
      case .find:
        [
          line(
            "folder", ("Choose where to look", "اختر مكان البحث"),
            (
              "Searching covers that folder and everything inside it.",
              "يشمل البحث هذا المجلد وكل ما بداخله."
            )),
          line(
            "doc.on.doc", ("Choose what to find", "اختر ما تبحث عنه"),
            (
              "Identical files are the safest to clean, because one copy always stays.",
              "الملفات المتطابقة أسهل ما يمكن تنظيفه، لأن نسخة واحدة تبقى دائمًا."
            )),
        ]
      case .apps:
        [
          line(
            "app.badge.checkmark", ("The app and its files", "التطبيق وملفاته"),
            (
              "Go together. Only files that are surely its own are in this group.",
              "تُزال معًا. لا تضم هذه المجموعة إلا ما تأكدنا أنه يخص التطبيق."
            )),
          line(
            "person.crop.square", ("Your data stays", "بياناتك تبقى"),
            (
              "Projects, accounts and saved work stay unless you tick them.",
              "تبقى مشاريعك وحساباتك وأعمالك المحفوظة ما لم تحددها."
            )),
          line(
            "trash", ("You can go back", "يمكنك التراجع"),
            (
              "Everything goes to the Trash. Put it back from there until you empty it.",
              "ينتقل كل شيء إلى السلة. استرجعه منها ما لم تُفرغها."
            )),
        ]
      case .disk:
        [
          line(
            "square.grid.2x2", ("Larger block, more space", "مربع أكبر يعني مساحة أكبر"),
            (
              "Each block is a file or folder. Press a folder to see inside it.",
              "كل مربع ملف أو مجلد. اضغط مجلدًا لترى ما بداخله."
            )),
          line(
            "eye", ("Only for looking", "للعرض فقط"),
            (
              "To remove something, show it in Finder and decide there.",
              "لحذف شيء، اعرضه في فايندر وقرر من هناك."
            )),
        ]
      case .tools:
        [
          line(
            "eye", ("Reports only", "تقارير فقط"),
            ("None of these change your Mac.", "لا يغيّر أي منها شيئًا في جهازك."))
        ]
      case .history:
        [
          line(
            "lock", ("Stays on this Mac", "يبقى على هذا الجهاز"),
            (
              "The last 30 scans and cleanups, without file names.",
              "آخر ٣٠ عملية فحص وتنظيف، بدون أسماء الملفات."
            ))
        ]
      }
    return Explanation(title: name(m.ar), lines: lines)
  }
}

extension Tool {
  @MainActor func explain(_ m: Model) -> Explanation {
    let text: (String, String) =
      switch self {
      case .dup:
        (
          "Compares the contents, not the names. Two files are listed only when every byte matches. Software projects and Windows programs are left out, because they may need both copies.",
          "يقارن المحتوى لا الأسماء. لا يُعرض ملفان إلا إذا تطابق محتواهما تمامًا. ولا تظهر ملفات المشاريع البرمجية وبرامج ويندوز، لأنها قد تحتاج إلى النسختين."
        )
      case .image:
        (
          "Finds photos that look close, such as several shots of one scene or a resized copy. They are not identical, so compare them first.",
          "يجد صورًا متقاربة، مثل عدة لقطات لمشهد واحد أو نسخة بمقاس مختلف. ليست متطابقة، فقارنها أولًا."
        )
      case .big:
        (
          "Lists the largest files. Large does not mean unneeded.",
          "يعرض أكبر الملفات. كبر الحجم لا يعني أنك لا تحتاج إليها."
        )
      case .empty:
        (
          "Folders without any file. They take almost no space; this only tidies up.",
          "مجلدات بدون أي ملف. لا تأخذ مساحة تُذكر، والفائدة في الترتيب."
        )
      case .broken:
        (
          "Czkawka looks for damaged files, then Miknasa tries to open each one with the Mac’s own tools. Only files that did not open are listed. Another app may still open one.",
          "يبحث Czkawka عن الملفات التالفة، ثم تجرّب مِكْنسَة فتح كل ملف بأدوات macOS نفسها. لا يظهر إلا ما لم يُفتح. وقد يفتحه تطبيق آخر."
        )
      case .video:
        (
          "Finds clips that look close. It needs the free FFmpeg tool, installed separately.",
          "يجد مقاطع متقاربة. يحتاج إلى أداة FFmpeg المجانية، وتُثبّت بشكل منفصل."
        )
      case .status:
        (
          "How busy the processor is now, and how long the Mac has been running.",
          "مدى انشغال المعالج الآن، ومدة تشغيل الجهاز."
        )
      case .uninstall:
        (
          "Choose an app to see its settings and other files. The app is not removed.",
          "اختر تطبيقًا لترى إعداداته وملفاته الأخرى. لا يُحذف التطبيق."
        )
      case .optimize:
        (
          "Lists system caches Mole could rebuild. Useful mainly when something misbehaves.",
          "يعرض ما يمكن لأداة Mole إعادة بنائه من ملفات النظام المؤقتة. يفيد غالبًا عند وجود مشكلة."
        )
      case .slim:
        (
          "Some apps carry a second version for older Intel Macs. This shows its size.",
          "بعض التطبيقات تحمل نسخة ثانية لأجهزة Intel الأقدم. هنا ترى حجمها."
        )
      case .purge:
        (
          "Folders such as node_modules and build that programming projects create again.",
          "مجلدات مثل node_modules و build تنشئها مشاريع البرمجة من جديد."
        )
      default: ("", "")
      }
    return Explanation(
      title: m.l(title.0, title.1),
      lines: [
        .init(
          symbol: "questionmark.circle", title: m.l("How it works", "كيف يعمل"),
          text: m.l(text.0, text.1))
      ])
  }
}
