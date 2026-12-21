/// 公共组件统一出口（P1-10）。
///
/// 新代码可从 `shared/widgets/app_widgets.dart` 统一引入通用组件；
/// 旧的 `ui/common.dart` 继续可用（本文件只是统一门面 + 已抽出的共享组件）。
library;

export 'package:youshu_app/shared/widgets/cards/app_card.dart';

export 'package:youshu_app/shared/widgets/common.dart'
    show
        checkMark,
        pickerHeader,
        pickerSearchField,
        pickerSectionLabel,
        pickerGroup,
        looksLikeErrorToast,
        showAppToast,
        Pressable,
        secondaryButton,
        pageAction,
        formPickerRow,
        showAppPickerSheet,
        navArrow,
        closeButton,
        TabLargeTitlePage,
        IcosPage,
        groupTitle,
        card,
        settingRow,
        optionRow,
        pickRow,
        pillChip,
        chartCard,
        emptyState,
        fieldHint,
        navRow,
        tagChip,
        tagIcon,
        icoGlyph,
        accountTypeIcon,
        iconTile,
        dot,
        icosSegmented,
        dashedTile,
        icosSwitch,
        primaryButton,
        askText,
        appNumberField,
        askConfirm,
        userAvatar,
        tabAction,
        tabActionGap,
        tabRoundAction,
        showCategoryPicker,
        benefitPurchaseDeleteHint;
