# PDF/X-4 が許す ICC 版のタグ台帳

ISO 15930-7:2010 の 6.4.2.1 と 6.4.3.3 は、出力プロファイルと ICCBased 色空間に以下の四つの版を認める。
この台帳は ICC が公開する各版の本文からタグ署名、許容データ型、出力クラスの必須条件を版別に引いた。
ISO 15076-1:2005 は ICC.1:2004-10 の v4.2 に対応する。
4 番目の資料は ICC の正誤表を組み込んだ公開版である。
タグの表は公開定義済みの署名を列挙する。
私有タグ、登録簿で追加された署名、各型の全バイト列制約は、この台帳だけでは確定しない。
v4.2 の公開型のフィールドは [型フィールド台帳](pdf-x-4-icc-v42-type-fields.md) に記録した。
版別のヘッダーは [ヘッダー台帳](pdf-x-4-icc-header-conditions.md)、旧版の固有型は [旧版型台帳](pdf-x-4-icc-legacy-type-fields.md)、v4.2 の型内の値域は [値域台帳](pdf-x-4-icc-v42-value-conditions.md) に記録した。
現行コードで判定する範囲は [実装残差](pdf-x-4-icc-implementation-gap.md) に記録した。
可変長データの境界は [v4.2 の `mluc` と `ncl2`](pdf-x-4-icc-v42-variable-mluc-ncl2.md)、[複合 LUT](pdf-x-4-icc-v42-variable-lut.md)、[`pseq` と `rcs2`](pdf-x-4-icc-v42-variable-sequence-response.md)、[旧版との差](pdf-x-4-icc-legacy-variable-differences.md) に記録した。

## 出典と検査単位

| 版 | 原典 | SHA-256 | プロファイルヘッダー | タグ表 | 出力クラス |
| --- | --- | --- | --- | --- | --- |
| ICC.1:1998-09 | [ICC 原典](https://archive.color.org/files/ICC-1_1998-09.PDF) | `a4b03e2083293f1144080016beb9b1b26ad07ac5c7cb10ce58ac8edd22f1cb6b` | §6.1 | §6.2 | §6.3.3 |
| ICC.1:2001-12 | [ICC 原典](https://archive.color.org/files/newiccspec.pdf) | `3a83151c617f50f644e408fa472acb997a0917645ac1a1de172b323ab368b67a` | §6.1 | §6.2 | §6.3.3 |
| ICC.1:2003-09 | [ICC 原典](https://archive.color.org/files/ICC1-V41.pdf) | `c1f35acf6601b85e3d7d8c60e600152102ef9cf64a611c6418686b5d2e4b253f` | §6.1 | §6.2 | §6.3.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | [ICC 原典](https://archive.color.org/files/ICC1v42_2006-05.pdf) | `68658b1112f8f5343221ea7fe36dfcff79775be60f5358bfad7c3f93c159d8c9` | §7.2 | §7.3 | §8.5 |

## 版共通の検査条件

各版ともファイルの先頭 128 バイトがヘッダーであり、サイズ、版、クラス、データ色空間、PCS、日時、`acsp` 署名、フラグ、レンダリングインテント、D50 基準の照明、予約領域を検査する。
ICC.1:1998-09 の 84〜127 バイトは予約領域である。
v4 系の 84〜99 バイトは Profile ID、100〜127 バイトは予約領域である。
タグ表では件数、各項目の 4 バイト署名、オフセット、長さ、署名重複、境界とパディングを検査する。
タグの型は以下の版別一覧に従う。
PDF/X-4 の出力インテントではヘッダーのクラスが `prtr` であり、データ色空間が出力条件の 1、3、4 成分に対応することを確認する。
ICCBased では PDF 側の `N` とプロファイルの成分数も一致させる。
値が型の最小長を満たすことに加え、型ごとに宣言された配列数、チャネル数、オフセット、曲線、CLUT の配置、整数範囲、予約バイトを検査する。
出力クラスが使わない公開タグにも公開型の構文検査が必要である。
私有タグには共通ヘッダー条件と登録された型定義が適用され、未入手の定義は判定不能として扱う。

## 出力プロファイルの必須タグ

「共通」は単色と多色の両方に適用する。
`chad` は測定に使った光源が D50 以外のときだけ必須である。

| 版 | 出力モデル | 必須タグ | 原典 |
| --- | --- | --- | --- |
| ICC.1:1998-09 | 共通 | profileDescriptionTag, mediaWhitePointTag, copyrightTag | §6.3.3 |
| ICC.1:1998-09 | 単色出力 | grayTRCTag。1998-09 は多次元 LUT を含めない。 | §6.3.3.1 |
| ICC.1:1998-09 | 多色出力 | AToB0Tag, AToB1Tag, AToB2Tag, BToA0Tag, BToA1Tag, BToA2Tag, gamutTag | §6.3.3.2 |
| ICC.1:2001-12 | 共通 | profileDescriptionTag, mediaWhitePointTag, copyrightTag, chromaticAdaptationTag（条件付き） | §6.3.3 |
| ICC.1:2001-12 | 単色出力 | grayTRCTag | §6.3.3.1 |
| ICC.1:2001-12 | 多色出力 | AToB0Tag, AToB1Tag, AToB2Tag, BToA0Tag, BToA1Tag, BToA2Tag, gamutTag | §6.3.3.2 |
| ICC.1:2003-09 | 共通 | profileDescriptionTag, mediaWhitePointTag, copyrightTag, chromaticAdaptationTag（条件付き） | §6.3.3 |
| ICC.1:2003-09 | 単色出力 | grayTRCTag | §6.3.3.1 |
| ICC.1:2003-09 | 多色出力 | AToB0Tag, AToB1Tag, AToB2Tag, BToA0Tag, BToA1Tag, BToA2Tag, gamutTag, colorantTableTag（xCLR の場合） | §6.3.3.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 共通 | profileDescriptionTag, mediaWhitePointTag, copyrightTag, chromaticAdaptationTag（条件付き） | §8.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 単色出力 | grayTRCTag | §8.5.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 多色出力 | AToB0Tag, AToB1Tag, AToB2Tag, BToA0Tag, BToA1Tag, BToA2Tag, gamutTag, colorantTableTag（xCLR の場合） | §8.5.2 |

## プロファイルクラス別の必須タグ

PDF/X-4 の出力インテントでは出力クラスに限定する。
ICCBased 色空間に置けるクラスは PDF Reference の条件でも絞られる。
形式上の各クラスは、ヘッダーのクラスと版に対応する必須タグを持つ。
「共通」は上の出力表の共通行と同じである。
DeviceLink はその共通行の例外とする。

| 版 | クラスとモデル | 共通以外の必須タグ | 出典節 |
| --- | --- | --- | --- |
| ICC.1:1998-09 | 入力、単色 | grayTRCTag | §6.3.1.1 |
| ICC.1:1998-09 | 入力、3成分マトリクス | redColorantTag, greenColorantTag, blueColorantTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.1.2 |
| ICC.1:1998-09 | 入力、LUT | AToB0Tag | §6.3.1.3 |
| ICC.1:1998-09 | 表示、単色 | grayTRCTag | §6.3.2.1 |
| ICC.1:1998-09 | 表示、RGB | redColorantTag, greenColorantTag, blueColorantTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.2.2 |
| ICC.1:1998-09 | DeviceLink | profileDescriptionTag, copyrightTag, profileSequenceDescTag, AToB0Tag | §6.3.4.1 |
| ICC.1:1998-09 | ColorSpace | AToB0Tag, BToA0Tag | §6.3.4.2 |
| ICC.1:1998-09 | Abstract | AToB0Tag | §6.3.4.3 |
| ICC.1:1998-09 | Named Color | namedColor2Tag | §6.3.4.4 |
| ICC.1:2001-12 | 入力、単色 | grayTRCTag | §6.3.1.1 |
| ICC.1:2001-12 | 入力、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.1.2 |
| ICC.1:2001-12 | 入力、LUT | AToB0Tag | §6.3.1.3 |
| ICC.1:2001-12 | 表示、単色 | grayTRCTag | §6.3.2.1 |
| ICC.1:2001-12 | 表示、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.2.2 |
| ICC.1:2001-12 | 表示、LUT | AToB0Tag, BToA0Tag | §6.3.2.3 |
| ICC.1:2001-12 | DeviceLink | profileDescriptionTag, copyrightTag, profileSequenceDescTag, AToB0Tag | §6.3.4.1 |
| ICC.1:2001-12 | ColorSpace | AToB0Tag, BToA0Tag | §6.3.4.2 |
| ICC.1:2001-12 | Abstract | AToB0Tag | §6.3.4.3 |
| ICC.1:2001-12 | Named Color | namedColor2Tag | §6.3.4.4 |
| ICC.1:2003-09 | 入力、単色 | grayTRCTag | §6.3.1.1 |
| ICC.1:2003-09 | 入力、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.1.2 |
| ICC.1:2003-09 | 入力、LUT | AToB0Tag | §6.3.1.3 |
| ICC.1:2003-09 | 表示、単色 | grayTRCTag | §6.3.2.1 |
| ICC.1:2003-09 | 表示、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §6.3.2.2 |
| ICC.1:2003-09 | 表示、LUT | AToB0Tag, BToA0Tag | §6.3.2.3 |
| ICC.1:2003-09 | DeviceLink | profileDescriptionTag, copyrightTag, profileSequenceDescTag, AToB0Tag, colorantTableTag（入力 xCLR の場合） | §6.3.4.1 |
| ICC.1:2003-09 | ColorSpace | AToB0Tag, BToA0Tag | §6.3.4.2 |
| ICC.1:2003-09 | Abstract | AToB0Tag | §6.3.4.3 |
| ICC.1:2003-09 | Named Color | namedColor2Tag | §6.3.4.4 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 入力、単色 | grayTRCTag | §8.3.4 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 入力、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §8.3.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 入力、LUT | AToB0Tag | §8.3.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 表示、単色 | grayTRCTag | §8.4.4 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 表示、3成分マトリクス | redMatrixColumnTag, greenMatrixColumnTag, blueMatrixColumnTag, redTRCTag, greenTRCTag, blueTRCTag | §8.4.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | 表示、LUT | AToB0Tag, BToA0Tag | §8.4.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | DeviceLink | profileDescriptionTag, copyrightTag, profileSequenceDescTag, AToB0Tag, colorantTableTag（入力 xCLR）、colorantTableOutTag（出力 xCLR） | §8.6 |
| ICC.1:2004-10（正誤表取込版、v4.2） | ColorSpace | AToB0Tag, BToA0Tag | §8.7 |
| ICC.1:2004-10（正誤表取込版、v4.2） | Abstract | AToB0Tag | §8.8 |
| ICC.1:2004-10（正誤表取込版、v4.2） | Named Color | namedColor2Tag | §8.9 |

1998-09 の単色プロファイルでは多次元 LUT を含めない。
2001-12 以後の単色プロファイルでは LUT タグが任意に入る場合がある。
マトリクスモデルは XYZ の PCS に限定する。

## 公開タグの版別署名と許容型

各行の署名は 4 バイトであり、空白もバイト値として扱う。
型名は各版の型定義節に解決する。

| 版 | タグ | 署名 | 許容型 | 出典節 |
| --- | --- | --- | --- | --- |
| ICC.1:1998-09 | AToB0Tag | `A2B0` | lut8Type or lut16Type | §6.4.1 |
| ICC.1:1998-09 | AToB1Tag | `A2B1` | lut8Type or lut16Type | §6.4.2 |
| ICC.1:1998-09 | AToB2Tag | `A2B2` | lut8Type or lut16Type | §6.4.3 |
| ICC.1:1998-09 | blueColorantTag | `bXYZ` | XYZType | §6.4.4 |
| ICC.1:1998-09 | blueTRCTag | `bTRC` | curveType | §6.4.5 |
| ICC.1:1998-09 | BToA0Tag | `B2A0` | lut8Type or lut16Type | §6.4.6 |
| ICC.1:1998-09 | BToA1Tag | `B2A1` | lut8Type or lut16Type | §6.4.7 |
| ICC.1:1998-09 | BToA2Tag | `B2A2` | lut8Type or lut16Type | §6.4.8 |
| ICC.1:1998-09 | calibrationDateTimeTag | `calt` | dateTimeType | §6.4.9 |
| ICC.1:1998-09 | charTargetTag | `targ` | textType | §6.4.10 |
| ICC.1:1998-09 | copyrightTag | `cprt` | textType | §6.4.11 |
| ICC.1:1998-09 | crdInfoTag | `crdi` | crdInfoType | §6.4.12 |
| ICC.1:1998-09 | deviceMfgDescTag | `dmnd` | textDescriptionType | §6.4.13 |
| ICC.1:1998-09 | deviceModelDescTag | `dmdd` | textDescriptionType | §6.4.14 |
| ICC.1:1998-09 | deviceSettingsTag | `devs` | deviceSettingsType | §6.4.15 |
| ICC.1:1998-09 | gamutTag | `gamt` | lut8Type or lut16Type | §6.4.16 |
| ICC.1:1998-09 | grayTRCTag | `kTRC` | curveType | §6.4.17 |
| ICC.1:1998-09 | greenColorantTag | `gXYZ` | XYZType | §6.4.18 |
| ICC.1:1998-09 | greenTRCTag | `gTRC` | curveType | §6.4.19 |
| ICC.1:1998-09 | luminanceTag | `lumi` | XYZType | §6.4.20 |
| ICC.1:1998-09 | measurementTag | `meas` | measurementType | §6.4.21 |
| ICC.1:1998-09 | mediaBlackPointTag | `bkpt` | XYZType | §6.4.22 |
| ICC.1:1998-09 | mediaWhitePointTag | `wtpt` | XYZType | §6.4.23 |
| ICC.1:1998-09 | namedColorTag | `ncol` | namedColorType | §6.4.24 |
| ICC.1:1998-09 | namedColor2Tag | `ncl2` | namedColor2Type | §6.4.25 |
| ICC.1:1998-09 | outputResponseTag | `resp` | responseCurveSet16Type | §6.4.26 |
| ICC.1:1998-09 | preview0Tag | `pre0` | lut8Type or lut16Type | §6.4.27 |
| ICC.1:1998-09 | preview1Tag | `pre1` | lut8Type or lut16Type | §6.4.28 |
| ICC.1:1998-09 | preview2Tag | `pre2` | lut8Type or lut16Type | §6.4.29 |
| ICC.1:1998-09 | profileDescriptionTag | `desc` | textDescriptionType | §6.4.30 |
| ICC.1:1998-09 | profileSequenceDescTag | `pseq` | profileSequenceDescType | §6.4.31 |
| ICC.1:1998-09 | ps2CRD0Tag | `psd0` | dataType | §6.4.32 |
| ICC.1:1998-09 | ps2CRD1Tag | `psd1` | dataType | §6.4.33 |
| ICC.1:1998-09 | ps2CRD2Tag | `psd2` | dataType | §6.4.34 |
| ICC.1:1998-09 | ps2CRD3Tag | `psd3` | dataType | §6.4.35 |
| ICC.1:1998-09 | ps2CSATag | `ps2s` | dataType | §6.4.36 |
| ICC.1:1998-09 | ps2RenderingIntentTag | `ps2i` | dataType | §6.4.37 |
| ICC.1:1998-09 | redColorantTag | `rXYZ` | XYZType | §6.4.38 |
| ICC.1:1998-09 | redTRCTag | `rTRC` | curveType | §6.4.39 |
| ICC.1:1998-09 | screeningDescTag | `scrd` | textDescriptionType | §6.4.40 |
| ICC.1:1998-09 | screeningTag | `scrn` | screeningType | §6.4.41 |
| ICC.1:1998-09 | technologyTag | `tech` | signatureType | §6.4.42 |
| ICC.1:1998-09 | ucrbgTag | `bfd␠` | ucrbgType | §6.4.43 |
| ICC.1:1998-09 | viewingCondDescTag | `vued` | textDescriptionType | §6.4.44 |
| ICC.1:1998-09 | viewingConditionsTag | `view` | viewingConditionsType | §6.4.45 |
| ICC.1:2001-12 | AToB0Tag | `A2B0` | lut8Type or lut16Type or lutAtoBType | §6.4.1 |
| ICC.1:2001-12 | AToB1Tag | `A2B1` | lut8Type or lut16Type or lutAtoBType | §6.4.2 |
| ICC.1:2001-12 | AToB2Tag | `A2B2` | lut8Type or lut16Type or lutAtoBType | §6.4.3 |
| ICC.1:2001-12 | blueMatrixColumnTag | `bXYZ` | XYZType | §6.4.4 |
| ICC.1:2001-12 | blueTRCTag | `bTRC` | curveType or parametricCurveType | §6.4.5 |
| ICC.1:2001-12 | BToA0Tag | `B2A0` | lut8Type or lut16Type or lutBtoAType | §6.4.6 |
| ICC.1:2001-12 | BToA1Tag | `B2A1` | lut8Type or lut16Type or lutBtoAType | §6.4.7 |
| ICC.1:2001-12 | BToA2Tag | `B2A2` | lut8Type or lut16Type or lutBtoAType | §6.4.8 |
| ICC.1:2001-12 | calibrationDateTimeTag | `calt` | dateTimeType | §6.4.9 |
| ICC.1:2001-12 | charTargetTag | `targ` | textType | §6.4.10 |
| ICC.1:2001-12 | chromaticAdaptationTag | `chad` | s15Fixed16ArrayType | §6.4.11 |
| ICC.1:2001-12 | chromaticityTag | `chrm` | chromaticityType | §6.4.12 |
| ICC.1:2001-12 | colorantOrderTag | `clro` | colorantOrderType | §6.4.13 |
| ICC.1:2001-12 | colorantTableTag | `clrt` | colorantTableType | §6.4.14 |
| ICC.1:2001-12 | copyrightTag | `cprt` | multiLocalizedUnicodeType | §6.4.15 |
| ICC.1:2001-12 | crdInfoTag | `crdi` | crdInfoType | §6.4.16 |
| ICC.1:2001-12 | deviceMfgDescTag | `dmnd` | multiLocalizedUnicodeType | §6.4.17 |
| ICC.1:2001-12 | deviceModelDescTag | `dmdd` | multiLocalizedUnicodeType | §6.4.18 |
| ICC.1:2001-12 | deviceSettingsTag | `devs` | deviceSettingsType | §6.4.19 |
| ICC.1:2001-12 | gamutTag | `gamt` | lut8Type or lut16Type or lutBtoAType | §6.4.20 |
| ICC.1:2001-12 | grayTRCTag | `kTRC` | curveType or parametricCurveType | §6.4.21 |
| ICC.1:2001-12 | greenMatrixColumnTag | `gXYZ` | XYZType | §6.4.22 |
| ICC.1:2001-12 | greenTRCTag | `gTRC` | curveType or parametricCurveType | §6.4.23 |
| ICC.1:2001-12 | luminanceTag | `lumi` | XYZType | §6.4.24 |
| ICC.1:2001-12 | measurementTag | `meas` | measurementType | §6.4.25 |
| ICC.1:2001-12 | mediaBlackPointTag | `bkpt` | XYZType | §6.4.26 |
| ICC.1:2001-12 | mediaWhitePointTag | `wtpt` | XYZType | §6.4.27 |
| ICC.1:2001-12 | namedColor2Tag | `ncl2` | namedColor2Type | §6.4.28 |
| ICC.1:2001-12 | outputResponseTag | `resp` | responseCurveSet16Type | §6.4.29 |
| ICC.1:2001-12 | preview0Tag | `pre0` | lut8Type or lut16Type or lutBtoAType | §6.4.30 |
| ICC.1:2001-12 | preview1Tag | `pre1` | lut8Type or lut16Type or lutBtoAType | §6.4.31 |
| ICC.1:2001-12 | preview2Tag | `pre2` | lut8Type or lut16Type or lutBtoAType | §6.4.32 |
| ICC.1:2001-12 | profileDescriptionTag | `desc` | multiLocalizedUnicodeType | §6.4.33 |
| ICC.1:2001-12 | profileSequenceDescTag | `pseq` | profileSequenceDescType | §6.4.34 |
| ICC.1:2001-12 | ps2CRD0Tag | `psd0` | dataType | §6.4.35 |
| ICC.1:2001-12 | ps2CRD1Tag | `psd1` | dataType | §6.4.36 |
| ICC.1:2001-12 | ps2CRD2Tag | `psd2` | dataType | §6.4.37 |
| ICC.1:2001-12 | ps2CRD3Tag | `psd3` | dataType | §6.4.38 |
| ICC.1:2001-12 | ps2CSATag | `ps2s` | dataType | §6.4.39 |
| ICC.1:2001-12 | ps2RenderingIntentTag | `ps2i` | dataType | §6.4.40 |
| ICC.1:2001-12 | redMatrixColumnTag | `rXYZ` | XYZType | §6.4.41 |
| ICC.1:2001-12 | redTRCTag | `rTRC` | curveType or parametricCurveType | §6.4.42 |
| ICC.1:2001-12 | screeningDescTag | `scrd` | multiLocalizedUnicodeType | §6.4.43 |
| ICC.1:2001-12 | screeningTag | `scrn` | screeningType | §6.4.44 |
| ICC.1:2001-12 | technologyTag | `tech` | signatureType | §6.4.45 |
| ICC.1:2001-12 | ucrbgTag | `bfd␠` | ucrbgType | §6.4.46 |
| ICC.1:2001-12 | viewingCondDescTag | `vued` | multiLocalizedUnicodeType | §6.4.47 |
| ICC.1:2001-12 | viewingConditionsTag | `view` | viewingConditionsType | §6.4.48 |
| ICC.1:2003-09 | AToB0Tag | `A2B0` | lut8Type or lut16Type or lutAtoBType | §6.4.1 |
| ICC.1:2003-09 | AToB1Tag | `A2B1` | lut8Type or lut16Type or lutAtoBType | §6.4.2 |
| ICC.1:2003-09 | AToB2Tag | `A2B2` | lut8Type or lut16Type or lutAtoBType | §6.4.3 |
| ICC.1:2003-09 | blueMatrixColumnTag | `bXYZ` | XYZType | §6.4.4 |
| ICC.1:2003-09 | blueTRCTag | `bTRC` | curveType or parametricCurveType | §6.4.5 |
| ICC.1:2003-09 | BToA0Tag | `B2A0` | lut8Type or lut16Type or lutBtoAType | §6.4.6 |
| ICC.1:2003-09 | BToA1Tag | `B2A1` | lut8Type or lut16Type or lutBtoAType | §6.4.7 |
| ICC.1:2003-09 | BToA2Tag | `B2A2` | lut8Type or lut16Type or lutBtoAType | §6.4.8 |
| ICC.1:2003-09 | calibrationDateTimeTag | `calt` | dateTimeType | §6.4.9 |
| ICC.1:2003-09 | charTargetTag | `targ` | textType | §6.4.10 |
| ICC.1:2003-09 | chromaticAdaptationTag | `chad` | s15Fixed16ArrayType | §6.4.11 |
| ICC.1:2003-09 | chromaticityTag | `chrm` | chromaticityType | §6.4.12 |
| ICC.1:2003-09 | colorantOrderTag | `clro` | colorantOrderType | §6.4.13 |
| ICC.1:2003-09 | colorantTableTag | `clrt` | colorantTableType | §6.4.14 |
| ICC.1:2003-09 | copyrightTag | `cprt` | multiLocalizedUnicodeType | §6.4.15 |
| ICC.1:2003-09 | deviceMfgDescTag | `dmnd` | multiLocalizedUnicodeType | §6.4.16 |
| ICC.1:2003-09 | deviceModelDescTag | `dmdd` | multiLocalizedUnicodeType | §6.4.17 |
| ICC.1:2003-09 | gamutTag | `gamt` | lut8Type or lut16Type or lutBtoAType | §6.4.18 |
| ICC.1:2003-09 | grayTRCTag | `kTRC` | curveType or parametricCurveType | §6.4.19 |
| ICC.1:2003-09 | greenMatrixColumnTag | `gXYZ` | XYZType | §6.4.20 |
| ICC.1:2003-09 | greenTRCTag | `gTRC` | curveType or parametricCurveType | §6.4.21 |
| ICC.1:2003-09 | luminanceTag | `lumi` | XYZType | §6.4.22 |
| ICC.1:2003-09 | measurementTag | `meas` | measurementType | §6.4.23 |
| ICC.1:2003-09 | mediaBlackPointTag | `bkpt` | XYZType | §6.4.24 |
| ICC.1:2003-09 | mediaWhitePointTag | `wtpt` | XYZType | §6.4.25 |
| ICC.1:2003-09 | namedColor2Tag | `ncl2` | namedColor2Type | §6.4.26 |
| ICC.1:2003-09 | outputResponseTag | `resp` | responseCurveSet16Type | §6.4.27 |
| ICC.1:2003-09 | preview0Tag | `pre0` | lut8Type or lut16Type or lutBtoAType | §6.4.28 |
| ICC.1:2003-09 | preview1Tag | `pre1` | lut8Type or lut16Type or lutBtoAType | §6.4.29 |
| ICC.1:2003-09 | preview2Tag | `pre2` | lut8Type or lut16Type or lutBtoAType | §6.4.30 |
| ICC.1:2003-09 | profileDescriptionTag | `desc` | multiLocalizedUnicodeType | §6.4.31 |
| ICC.1:2003-09 | profileSequenceDescTag | `pseq` | profileSequenceDescType | §6.4.32 |
| ICC.1:2003-09 | redMatrixColumnTag | `rXYZ` | XYZType | §6.4.33 |
| ICC.1:2003-09 | redTRCTag | `rTRC` | curveType or parametricCurveType | §6.4.34 |
| ICC.1:2003-09 | technologyTag | `tech` | signatureType | §6.4.35 |
| ICC.1:2003-09 | viewingCondDescTag | `vued` | multiLocalizedUnicodeType | §6.4.36 |
| ICC.1:2003-09 | viewingConditionsTag | `view` | viewingConditionsType | §6.4.37 |
| ICC.1:2004-10（正誤表取込版、v4.2） | AToB0Tag | `A2B0` | lut8Type or lut16Type or lutAtoBType | §9.2.1 |
| ICC.1:2004-10（正誤表取込版、v4.2） | AToB1Tag | `A2B1` | lut8Type or lut16Type or lutAtoBType | §9.2.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | AToB2Tag | `A2B2` | lut8Type or lut16Type or lutAtoBType | §9.2.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | blueMatrixColumnTag | `bXYZ` | XYZType | §9.2.4 |
| ICC.1:2004-10（正誤表取込版、v4.2） | blueTRCTag | `bTRC` | curveType or parametricCurveType | §9.2.5 |
| ICC.1:2004-10（正誤表取込版、v4.2） | BToA0Tag | `B2A0` | lut8Type or lut16Type or lutBtoAType | §9.2.6 |
| ICC.1:2004-10（正誤表取込版、v4.2） | BToA1Tag | `B2A1` | lut8Type or lut16Type or lutBtoAType | §9.2.7 |
| ICC.1:2004-10（正誤表取込版、v4.2） | BToA2Tag | `B2A2` | lut8Type or lut16Type or lutBtoAType | §9.2.8 |
| ICC.1:2004-10（正誤表取込版、v4.2） | calibrationDateTimeTag | `calt` | dateTimeType | §9.2.9 |
| ICC.1:2004-10（正誤表取込版、v4.2） | charTargetTag | `targ` | textType | §9.2.10 |
| ICC.1:2004-10（正誤表取込版、v4.2） | chromaticAdaptationTag | `chad` | s15Fixed16ArrayType | §9.2.11 |
| ICC.1:2004-10（正誤表取込版、v4.2） | chromaticityTag | `chrm` | chromaticity type | §9.2.12 |
| ICC.1:2004-10（正誤表取込版、v4.2） | colorantOrderTag | `clro` | colorantOrderType | §9.2.13 |
| ICC.1:2004-10（正誤表取込版、v4.2） | colorantTableTag | `clrt` | colorantTableType | §9.2.14 |
| ICC.1:2004-10（正誤表取込版、v4.2） | colorantTableOutTag | `clot` | colorantTableType | §9.2.14.1 |
| ICC.1:2004-10（正誤表取込版、v4.2） | copyrightTag | `cprt` | multiLocalizedUnicodeType | §9.2.15 |
| ICC.1:2004-10（正誤表取込版、v4.2） | deviceMfgDescTag | `dmnd` | multiLocalizedUnicodeType | §9.2.16 |
| ICC.1:2004-10（正誤表取込版、v4.2） | deviceModelDescTag | `dmdd` | multiLocalizedUnicodeType | §9.2.17 |
| ICC.1:2004-10（正誤表取込版、v4.2） | gamutTag | `gamt` | lut8Type or lut16Type or lutBtoAType | §9.2.18 |
| ICC.1:2004-10（正誤表取込版、v4.2） | grayTRCTag | `kTRC` | curveType or parametricCurveType | §9.2.19 |
| ICC.1:2004-10（正誤表取込版、v4.2） | greenMatrixColumnTag | `gXYZ` | XYZType | §9.2.20 |
| ICC.1:2004-10（正誤表取込版、v4.2） | greenTRCTag | `gTRC` | curveType or parametricCurveType | §9.2.21 |
| ICC.1:2004-10（正誤表取込版、v4.2） | luminanceTag | `lumi` | XYZType | §9.2.22 |
| ICC.1:2004-10（正誤表取込版、v4.2） | measurementTag | `meas` | measurementType | §9.2.23 |
| ICC.1:2004-10（正誤表取込版、v4.2） | mediaBlackPointTag | `bkpt` | XYZType | §9.2.24 |
| ICC.1:2004-10（正誤表取込版、v4.2） | mediaWhitePointTag | `wtpt` | XYZType | §9.2.25 |
| ICC.1:2004-10（正誤表取込版、v4.2） | namedColor2Tag | `ncl2` | namedColor2Type | §9.2.26 |
| ICC.1:2004-10（正誤表取込版、v4.2） | outputResponseTag | `resp` | responseCurveSet16Type | §9.2.27 |
| ICC.1:2004-10（正誤表取込版、v4.2） | preview0Tag | `pre0` | lut8Type or lut16Type or lutBtoAType | §9.2.28 |
| ICC.1:2004-10（正誤表取込版、v4.2） | preview1Tag | `pre1` | lut8Type or lut16Type or lutBtoAType | §9.2.29 |
| ICC.1:2004-10（正誤表取込版、v4.2） | preview2Tag | `pre2` | lut8Type or lut16Type or lutBtoAType | §9.2.30 |
| ICC.1:2004-10（正誤表取込版、v4.2） | profileDescriptionTag | `desc` | multiLocalizedUnicodeType | §9.2.31 |
| ICC.1:2004-10（正誤表取込版、v4.2） | profileSequenceDescTag | `pseq` | profileSequenceDescType | §9.2.32 |
| ICC.1:2004-10（正誤表取込版、v4.2） | redMatrixColumnTag | `rXYZ` | XYZType | §9.2.33 |
| ICC.1:2004-10（正誤表取込版、v4.2） | redTRCTag | `rTRC` | curveType or parametricCurveType | §9.2.34 |
| ICC.1:2004-10（正誤表取込版、v4.2） | technologyTag | `tech` | signatureType | §9.2.35 |
| ICC.1:2004-10（正誤表取込版、v4.2） | viewingCondDescTag | `vued` | multiLocalizedUnicodeType | §9.2.36 |
| ICC.1:2004-10（正誤表取込版、v4.2） | viewingConditionsTag | `view` | viewingConditionsType | §9.2.37 |

## 公開タグ型の版別定義

この表は許容型の構造を確認する際の出典節を示す。
各節には型署名、固定領域、変動長領域および条件付きデータの規則がある。

| 版 | 型 | 4バイト署名 | 出典節 |
| --- | --- | --- | --- |
| ICC.1:1998-09 | crdInfoType | `crdi` | §6.5.1 |
| ICC.1:1998-09 | curveType | `curv` | §6.5.2 |
| ICC.1:1998-09 | dataType | `data` | §6.5.3 |
| ICC.1:1998-09 | dateTimeType | `dtim` | §6.5.4 |
| ICC.1:1998-09 | deviceSettingsType | `devs` | §6.5.5 |
| ICC.1:1998-09 | lut16Type | `mft2` | §6.5.6 |
| ICC.1:1998-09 | lut8Type | `mft1` | §6.5.7 |
| ICC.1:1998-09 | measurementType | `meas` | §6.5.8 |
| ICC.1:1998-09 | namedColorType | `ncol` | §6.5.9 |
| ICC.1:1998-09 | namedColor2Type | `ncl2` | §6.5.10 |
| ICC.1:1998-09 | profileSequenceDescType | `pseq` | §6.5.11 |
| ICC.1:1998-09 | responseCurveSet16Type | `rcs2` | §6.5.12 |
| ICC.1:1998-09 | s15Fixed16ArrayType | `sf32` | §6.5.13 |
| ICC.1:1998-09 | screeningType | `scrn` | §6.5.14 |
| ICC.1:1998-09 | signatureType | `sig␠` | §6.5.15 |
| ICC.1:1998-09 | textDescriptionType | `desc` | §6.5.16 |
| ICC.1:1998-09 | textType | `text` | §6.5.17 |
| ICC.1:1998-09 | u16Fixed16ArrayType | `uf32` | §6.5.18 |
| ICC.1:1998-09 | ucrbgType | `bfd␠` | §6.5.19 |
| ICC.1:1998-09 | uInt16ArrayType | `ui16` | §6.5.20 |
| ICC.1:1998-09 | uInt32ArrayType | `ui32` | §6.5.21 |
| ICC.1:1998-09 | uInt64ArrayType | `ui64` | §6.5.22 |
| ICC.1:1998-09 | uInt8ArrayType | `ui08` | §6.5.23 |
| ICC.1:1998-09 | viewingConditionsType | `view` | §6.5.24 |
| ICC.1:1998-09 | XYZType | `XYZ␠` | §6.5.25 |
| ICC.1:2001-12 | chromaticityType | `chrm` | §6.5.1 |
| ICC.1:2001-12 | colorantOrderType | `clro` | §6.5.2 |
| ICC.1:2001-12 | colorantTableType | `clrt` | §6.5.3 |
| ICC.1:2001-12 | crdInfoType | `crdi` | §6.5.4 |
| ICC.1:2001-12 | curveType | `curv` | §6.5.5 |
| ICC.1:2001-12 | dataType | `data` | §6.5.6 |
| ICC.1:2001-12 | dateTimeType | `dtim` | §6.5.7 |
| ICC.1:2001-12 | deviceSettingsType | `devs` | §6.5.8 |
| ICC.1:2001-12 | lut16Type | `mft2` | §6.5.9 |
| ICC.1:2001-12 | lut8Type | `mft1` | §6.5.10 |
| ICC.1:2001-12 | lutAtoBType | `mAB␠` | §6.5.11 |
| ICC.1:2001-12 | lutBtoAType | `mBA␠` | §6.5.12 |
| ICC.1:2001-12 | measurementType | `meas` | §6.5.13 |
| ICC.1:2001-12 | multiLocalizedUnicodeType | `mluc` | §6.5.14 |
| ICC.1:2001-12 | namedColor2Type | `ncl2` | §6.5.15 |
| ICC.1:2001-12 | parametricCurveType | `para` | §6.5.16 |
| ICC.1:2001-12 | profileSequenceDescType | `pseq` | §6.5.17 |
| ICC.1:2001-12 | responseCurveSet16Type | `rcs2` | §6.5.18 |
| ICC.1:2001-12 | s15Fixed16ArrayType | `sf32` | §6.5.19 |
| ICC.1:2001-12 | screeningType | `scrn` | §6.5.20 |
| ICC.1:2001-12 | signatureType | `sig␠` | §6.5.21 |
| ICC.1:2001-12 | textType | `text` | §6.5.22 |
| ICC.1:2001-12 | u16Fixed16ArrayType | `uf32` | §6.5.23 |
| ICC.1:2001-12 | ucrbgType | `bfd␠` | §6.5.24 |
| ICC.1:2001-12 | uInt16ArrayType | `ui16` | §6.5.25 |
| ICC.1:2001-12 | uInt32ArrayType | `ui32` | §6.5.26 |
| ICC.1:2001-12 | uInt64ArrayType | `ui64` | §6.5.27 |
| ICC.1:2001-12 | uInt8ArrayType | `ui08` | §6.5.28 |
| ICC.1:2001-12 | viewingConditionsType | `view` | §6.5.29 |
| ICC.1:2001-12 | XYZType | `XYZ␠` | §6.5.30 |
| ICC.1:2003-09 | chromaticityType | `chrm` | §6.5.1 |
| ICC.1:2003-09 | colorantOrderType | `clro` | §6.5.2 |
| ICC.1:2003-09 | colorantTableType | `clrt` | §6.5.3 |
| ICC.1:2003-09 | curveType | `curv` | §6.5.4 |
| ICC.1:2003-09 | dataType | `data` | §6.5.5 |
| ICC.1:2003-09 | dateTimeType | `dtim` | §6.5.6 |
| ICC.1:2003-09 | lut16Type | `mft2` | §6.5.7 |
| ICC.1:2003-09 | lut8Type | `mft1` | §6.5.8 |
| ICC.1:2003-09 | lutAtoBType | `mAB␠` | §6.5.9 |
| ICC.1:2003-09 | lutBtoAType | `mBA␠` | §6.5.10 |
| ICC.1:2003-09 | measurementType | `meas` | §6.5.11 |
| ICC.1:2003-09 | multiLocalizedUnicodeType | `mluc` | §6.5.12 |
| ICC.1:2003-09 | namedColor2Type | `ncl2` | §6.5.13 |
| ICC.1:2003-09 | parametricCurveType | `para` | §6.5.14 |
| ICC.1:2003-09 | profileSequenceDescType | `pseq` | §6.5.15 |
| ICC.1:2003-09 | responseCurveSet16Type | `rcs2` | §6.5.16 |
| ICC.1:2003-09 | s15Fixed16ArrayType | `sf32` | §6.5.17 |
| ICC.1:2003-09 | signatureType | `sig␠` | §6.5.18 |
| ICC.1:2003-09 | textType | `text` | §6.5.19 |
| ICC.1:2003-09 | u16Fixed16ArrayType | `uf32` | §6.5.20 |
| ICC.1:2003-09 | uInt16ArrayType | `ui16` | §6.5.21 |
| ICC.1:2003-09 | uInt32ArrayType | `ui32` | §6.5.22 |
| ICC.1:2003-09 | uInt64ArrayType | `ui64` | §6.5.23 |
| ICC.1:2003-09 | uInt8ArrayType | `ui08` | §6.5.24 |
| ICC.1:2003-09 | viewingConditionsType | `view` | §6.5.25 |
| ICC.1:2003-09 | XYZType | `XYZ␠` | §6.5.26 |
| ICC.1:2004-10（正誤表取込版、v4.2） | chromaticityType | `chrm` | §10.2 |
| ICC.1:2004-10（正誤表取込版、v4.2） | colorantOrderType | `clro` | §10.3 |
| ICC.1:2004-10（正誤表取込版、v4.2） | colorantTableType | `clrt` | §10.4 |
| ICC.1:2004-10（正誤表取込版、v4.2） | curveType | `curv` | §10.5 |
| ICC.1:2004-10（正誤表取込版、v4.2） | dataType | `data` | §10.6 |
| ICC.1:2004-10（正誤表取込版、v4.2） | dateTimeType | `dtim` | §10.7 |
| ICC.1:2004-10（正誤表取込版、v4.2） | lut16Type | `mft2` | §10.8 |
| ICC.1:2004-10（正誤表取込版、v4.2） | lut8Type | `mft1` | §10.9 |
| ICC.1:2004-10（正誤表取込版、v4.2） | lutAtoBType | `mAB␠` | §10.10 |
| ICC.1:2004-10（正誤表取込版、v4.2） | lutBtoAType | `mBA␠` | §10.11 |
| ICC.1:2004-10（正誤表取込版、v4.2） | measurementType | `meas` | §10.12 |
| ICC.1:2004-10（正誤表取込版、v4.2） | multiLocalizedUnicodeType | `mluc` | §10.13 |
| ICC.1:2004-10（正誤表取込版、v4.2） | namedColor2Type | `ncl2` | §10.14 |
| ICC.1:2004-10（正誤表取込版、v4.2） | parametricCurveType | `para` | §10.15 |
| ICC.1:2004-10（正誤表取込版、v4.2） | profileSequenceDescType | `pseq` | §10.16 |
| ICC.1:2004-10（正誤表取込版、v4.2） | responseCurveSet16Type | `rcs2` | §10.17 |
| ICC.1:2004-10（正誤表取込版、v4.2） | s15Fixed16ArrayType | `sf32` | §10.18 |
| ICC.1:2004-10（正誤表取込版、v4.2） | signatureType | `sig␠` | §10.19 |
| ICC.1:2004-10（正誤表取込版、v4.2） | textType | `text` | §10.20 |
| ICC.1:2004-10（正誤表取込版、v4.2） | u16Fixed16ArrayType | `uf32` | §10.21 |
| ICC.1:2004-10（正誤表取込版、v4.2） | uInt16ArrayType | `ui16` | §10.22 |
| ICC.1:2004-10（正誤表取込版、v4.2） | uInt32ArrayType | `ui32` | §10.23 |
| ICC.1:2004-10（正誤表取込版、v4.2） | uInt64ArrayType | `ui64` | §10.24 |
| ICC.1:2004-10（正誤表取込版、v4.2） | uInt8ArrayType | `ui08` | §10.25 |
| ICC.1:2004-10（正誤表取込版、v4.2） | viewingConditionsType | `view` | §10.26 |
| ICC.1:2004-10（正誤表取込版、v4.2） | XYZType | `XYZ␠` | §10.27 |

## 現行実装との残差

- 現行 `Color.hs` はヘッダーの一部の値、出力クラス、成分数、版、Profile ID を調べる。全公開タグの署名、許容型、版ごとの必須タグ、各型のバイト列構造、タグの重なりや範囲をこの台帳と照合する処理が残る。
- v4.2 の公開型は別の型フィールド台帳に上位フィールドを展開した。旧版の固有型も上位構造を別の台帳に記録した。旧版の共有型の版別下位条件と v4.2 の一部の可変長の内部条件は、まだ個別の述語に展開していない。実装前に版別の正例と単一条件を破る反例を結び付ける。
- ICC の私有タグと追加登録署名は各版の拡張方針、登録簿に従って扱う。未知の署名を一律の違反にすると、許されたプロファイルを誤って不適合にする。

## 抽出と自己点検

`pdftotext -layout` による原典の抽出から、タグ定義見出しと直後の署名、許容型を照合した。
タグの行数は版順に 45、48、37、38 件、型定義は 25、30、26、26 件である。
見出しごとに署名と許容型を得られない行は 0 件である。
出力クラスの必須タグは各版の出力プロファイル節の表または列挙と照合した。
