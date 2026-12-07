; ============================================================
; MZ-1500 互換モニタROM — EXT.ROM (9Z-502M 相当, $E800-$FFFF)
; クリーンルーム実装: 仕様は KB (knowledge-base/) と自分の
; エミュレータ実装からのみ取得。Sharp のソースリストは不使用。
;
; 内容: 初期化 → 起動メッセージ → 起動キー判定 →
;       自動ブート (FD → CMOS RAM → QD) → メニュー / コマンドループ
;       QDIO ($FA00) はコマンド 01〜06（Write BSD マルチブロック / QDPE 上限 / $D000+ 対応）を実装。
;
; ビルド: .\build.ps1 (sjasmplus) → EXT.ROM 6144 バイト
; ============================================================

; ---- ワークエリア (KB 02 §6 の配置に従う) ----
; 注: L=CMT読込, S=SAVE, V=VERIFY, EB/ES=CMOS, Q/QD/QF/QS=QD, F=FD, D=DUMP, M=MODIFY, H=HELP, J=JUMP, X=MENU
IBUFE   EQU $10F0           ; 情報ブロックバッファ (64B 使用)
QDPA    EQU $1130           ; QDIO コマンド
QDPB    EQU $1131           ; QDIO サブパラメータ
QDPC    EQU $1132           ; QDIO アドレス1 (word)
QDPE    EQU $1134           ; QDIO 長さ1 (word)
QDPG    EQU $1136           ; QDIO アドレス2 (word)
QDPI    EQU $1138           ; QDIO 長さ2 (word)
HDPT    EQU $113D           ; QD ヘッダポイント
QR_IDX  EQU $113E           ; QDIO Read 用: 現在のファイル番号
QR_TGT  EQU $113F           ; QDIO Read 用: 対象ファイル番号
; QDIO 内部ワーク ($113A-$1149)
QW_CNT  EQU $113A           ; ブロックファイルのファイル数
QW_SIZE EQU $113B           ; 最後に読んだブロックのサイズ (word)
QW_FLAG EQU $1140           ; 最後に読んだブロックのフラグ
QCRC    EQU $1142           ; CRC 作業 (word)
QDST    EQU $1144           ; ブロック読みの格納先 (word)
QMAX    EQU $1146           ; 格納上限 (word)
QSTORD  EQU $1148           ; 格納済みバイト数 (word)
INBUF   EQU $11A4           ; キーボード入力バッファ (KEYBUF 領域)
; 自前ワーク ($11D0-$11EF)
CURSOR  EQU $11D0           ; テキスト VRAM カーソル (word)
BOOTDEV EQU $11D2           ; 起動デバイス文字
FDCYL   EQU $11D3           ; FD 現在シリンダ ($FF=不明)
TMPW    EQU $11D4           ; 汎用 word
LD_ORG  EQU $11D6           ; ロード開始アドレス (CRC 後計算用)
CRCPTR  EQU $11D8           ; CRC 後計算の現在アドレス
CHUNK   EQU $11DA           ; CRC 後計算のチャンク長
QB_PEND EQU $11DC           ; 予約
DMPPTR  EQU $11DE           ; D コマンド次回ダンプアドレス (word)
LD_SIZE EQU $11E0           ; スタブ用: 全サイズ (word)
LD_LSEC EQU $11E2           ; スタブ用: FD 論理セクタ (word)
LD_DEST EQU $11E4           ; スタブ用: 格納先 (word)
LD_LEFT EQU $11E6           ; スタブ用: 残りバイト数 (word)
LD_CRC  EQU $11E8           ; スタブ用: CRC 継承値 (word)
LD_EXEC EQU $11EA           ; スタブ用: 実行アドレス (word)
LD_FLG  EQU $11EC           ; スタブ用: bit0=E0も適用, bit1=$0000特例
LD_SOFF EQU $11ED           ; スタブ用: FD 初回セクタ内オフセット
ERRCODE EQU $11EE           ; 最後のエラーコード (0=なし)
CURATTR EQU $11EF           ; 現在の文字属性 ($D800用, 既定=$70)
DEFATTR EQU $70             ; 既定の文字属性 (白文字/黒背景)
STUB    EQU $1040           ; RAM トランポリンの配置先
TRAMP   EQU $1040           ; OUT (E1) → LDIR → OUT (E3) → RET
JMPGO   EQU $1047           ; OUT (E1) → JP (HL)
ZGO     EQU $104A           ; OUT (E1) → LDIR → JP $0000
POKE_HI EQU $1051           ; OUT (E1) → LD (HL),B → OUT (E3) → RET
FDSEC   EQU $C000           ; FD セクタバッファ (256B)
QDSCR   EQU $C100           ; QD 情報ブロック読み捨て用 (64B)

    ORG $E800

; ------------------------------------------------------------
; ジャンプテーブル (IPL との契約。ブラックボックス検証済み:
; 先頭 $00 が EXT 在席シグネチャで、IPL は $E800 を実行して渡す)
; ------------------------------------------------------------
    DB $00                  ; $E800: シグネチャ / NOP
    JP STARTX               ; $E801: コールドスタート本体 ($E810)
    JP CMDLP                ; $E804: コマンド待ちループ入口
    JP PSGMUTE              ; $E807: PSG 消音
    JP PALINIT              ; $E80A: パレット初期化
    JP QDIO                 ; $E80D: QDIO ($FA00)

; ------------------------------------------------------------
; コールドスタート ($E810)
; ------------------------------------------------------------
STARTX:
    DI
    LD SP,$10F0
    IM 1
    ; --- 8255 PPI: A出力 / B入力 / C上位入力 / C下位出力 ---
    LD HL,$E003
    LD (HL),$8A
    LD (HL),$01             ; BSR: PC0=1 → SOUNDMSK (BEEP ゲート) ON
    LD (HL),$05             ; BSR: PC2=1 → タイマ INT ゲート ON (COLD の ch1=15700/ch2=43200 を維持)
    LD (HL),$02             ; BSR: PC1=0 (WDATA Low)
    LD (HL),$06             ; BSR: PC3=0 → CMT モータ OFF
    ; --- 8253 ch0 のみ念のため消音初期化 (ch1=15700, ch2=43200 は COLD の契約を維持) ---
    LD A,$36
    LD ($E007),A
    XOR A
    LD ($E004),A
    LD ($E004),A
    LD ($E008),A
    ; --- ボイスボード リセット (KB 02 §1.1) ---
    LD A,$B0
    OUT ($E8),A
    ; --- Z80 PIO: $FC=A制御 / $FD=B制御 (MZ-1500 はアドレス入替え) ---
    LD A,$CF                ; ポートA モード3
    OUT ($FC),A
    LD A,$33                ; A: PA0,1,4,5 を入力
    OUT ($FC),A
    LD A,$03                ; A: 割り込み禁止
    OUT ($FC),A
    LD A,$CF                ; ポートB モード3
    OUT ($FD),A
    XOR A                   ; B: 全ビット出力 (プリンタデータ)
    OUT ($FD),A
    LD A,$03                ; B: 割り込み禁止
    OUT ($FD),A
    ; --- PSG 消音 / パレット (公開エントリ経由) ---
    CALL PSGMUTE
    CALL PALINIT
    ; --- SIO チャネルリセット (本設定は QDIO 使用時) ---
    LD A,$18
    OUT ($F6),A
    LD A,$18
    OUT ($F7),A
    ; --- ワークエリア クリア ($1000-$11FF) ---
    LD HL,$1000
    LD BC,$0200
SX_WK:
    LD (HL),$00
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,SX_WK
    ; --- 割り込みベクタ $1038 = JP TIMERSTUB ---
    LD A,$C3
    LD ($1038),A
    LD HL,TIMERSTUB
    LD ($1039),HL
    ; --- サウンド / 音楽ワーク初期値 (純正モニタ初期契約) ---
    LD A,$04
    LD ($119E),A            ; TEMPW = 4
    LD A,$02
    LD ($11A0),A            ; default work = 2
    LD HL,$03F8
    LD ($11A1),HL           ; MFM default = $03F8 (~880 Hz)
    ; --- 終了スタブを RAM に配置 ---
    CALL TrampRestore
    LD HL,$1200
    LD (DMPPTR),HL
    ; --- 画面クリア + PCG クリア ---
    CALL CLS
    LD HL,PCGCLR_SRC
    LD DE,$C000
    LD BC,PCGCLR_LEN
    LDIR
    CALL $C000
    ; --- 起動メッセージ (独自文言) ---
    LD HL,MSG_BANNER
    CALL PrintStr
    ; --- 起動キー走査 (約0.4秒の窓) ---
    LD B,40
SX_KEY:
    CALL ScanKey
    CP 'M'
    JP Z,CMDLP
    CP 'Q'
    JR Z,SX_QD
    CP 'C'
    JR Z,SX_CMT
    CP 'F'
    JR Z,SX_FD
    PUSH BC
    LD BC,1400
    CALL DELAY
    POP BC
    DJNZ SX_KEY
    JR SX_AUTO
SX_QD:
    CALL QdBoot
    JP MENU
SX_CMT:
    CALL CmtBoot
    JP MENU
SX_FD:
    CALL FdBoot
    JP MENU
SX_AUTO:
    ; --- 自動ブート: FD → CMOS RAM → QD ---
    CALL FdBoot
    CALL CmosBoot
    CALL QdBoot
    JP MENU

; タイマ割り込みスタブ (現時点では即戻りのみ)
TIMERSTUB:
    EI
    RETI

; ------------------------------------------------------------
; PSG 消音 ($E807 の実体): $9F/$BF/$DF/$FF を両チップへ
; ------------------------------------------------------------
PSGMUTE:
    PUSH AF
    LD A,$9F
    OUT ($E9),A
    LD A,$BF
    OUT ($E9),A
    LD A,$DF
    OUT ($E9),A
    LD A,$FF
    OUT ($E9),A
    POP AF
    RET

; ------------------------------------------------------------
; パレット初期化 ($E80A の実体): OUT ($F1) に (i<<4)|i を 0..7
; ------------------------------------------------------------
PALINIT:
    PUSH AF
    PUSH BC
    XOR A
    OUT ($F0),A             ; プライオリティ: 通常 (PCG 非表示)
    LD B,8
    XOR A
PAL_L:
    OUT ($F1),A
    ADD A,$11
    DJNZ PAL_L
    POP BC
    POP AF
    RET

; ------------------------------------------------------------
; PCG クリア用コード (RAM $C000 にコピーして実行する。
; $D000-$EFFF が PCG に切り替わるため ROM からは実行できない)
; ------------------------------------------------------------
PCGCLR_SRC:
    LD A,1
PCG_L1:
    OUT ($E5),A             ; PCG プレーン 1=B, 2=R, 3=G をマップ
    PUSH AF
    LD HL,$D000
    LD DE,$D001
    LD BC,$1FFF
    LD (HL),0
    LDIR
    POP AF
    INC A
    CP 4
    JR NZ,PCG_L1
    OUT ($E6),A             ; PCG マップ解除
    RET
PCGCLR_END:
PCGCLR_LEN EQU PCGCLR_END - PCGCLR_SRC

; ------------------------------------------------------------
; 画面クリア: テキスト/PCGコード = $00, アトリビュート = DEFATTR ($70)
; ------------------------------------------------------------
CLS:
    LD HL,$D000
    LD DE,$D001
    LD BC,2047
    LD (HL),0
    LDIR
    LD HL,$D800
    LD DE,$D801
    LD BC,2047
    LD (HL),DEFATTR
    LDIR
    LD HL,$D000
    LD (CURSOR),HL
    LD A,DEFATTR
    LD (CURATTR),A
    RET

; ------------------------------------------------------------
; 遅延: BC 回ループ (約26T/回)。BC は破壊される
; ------------------------------------------------------------
DELAY:
    DEC BC
    LD A,B
    OR C
    JR NZ,DELAY
    RET

; ------------------------------------------------------------
; 文字出力: A = ASCII → 表示コード変換してカーソル位置へ
; ------------------------------------------------------------
PutCh:
    PUSH HL
    PUSH AF
    CALL A2D
    LD HL,(CURSOR)
    LD (HL),A
    SET 3,H                 ; $D0xx -> $D8xx (属性VRAM)
    LD A,(CURATTR)
    LD (HL),A
    RES 3,H
    INC HL
    LD (CURSOR),HL
    PUSH DE
    LD DE,$D3E8             ; 画面末尾 ($D000 + 40*25)
    OR A
    SBC HL,DE
    POP DE
    CALL NC,ScrollUp
    POP AF
    POP HL
    RET

; ASCII → MZ 表示コード (FONT 実測 / ADCN_TBL 準拠)
A2D:
    CP ' '
    JR Z,A2D_SP
    CP 'A'
    JR C,A2D_NUM
    CP 'Z'+1
    JR C,A2D_UP
    CP 'a'
    JR C,A2D_SYM
    CP 'z'+1
    JR C,A2D_LOW
    JR A2D_SYM
A2D_SP:
    XOR A                   ; ' ' → $00
    RET
A2D_UP:
    SUB $40                 ; 'A'-'Z' → $01-$1A
    RET
A2D_LOW:
    SUB $60                 ; 'a'-'z' → 大文字と同じコード
    RET
A2D_NUM:
    CP '0'
    JR C,A2D_SYM
    CP '9'+1
    JR NC,A2D_SYM
    SUB $10                 ; '0'-'9' → $20-$29
    RET
A2D_SYM:
    PUSH HL
    PUSH BC
    LD HL,A2D_TBL
    LD B,A
A2D_SL:
    LD A,(HL)
    OR A
    JR Z,A2D_NF
    INC HL
    CP B
    JR Z,A2D_HIT
    INC HL
    JR A2D_SL
A2D_HIT:
    LD A,(HL)
    JR A2D_POP
A2D_NF:
    LD A,$2E                ; 未対応文字は '.' で代替
A2D_POP:
    POP BC
    POP HL
    RET
A2D_TBL:
    DB '-', $2A, '.', $2E, '/', $2D, ':', $4F, '!', $61, '*', $6B, '+', $6A
    DB '=', $2B, ';', $2C, '(', $68, ')', $69, '<', $51, '>', $57, '[', $52
    DB ']', $54, '$', $64, '%', $65, '#', $63, '"', $62, '&', $66, $27, $67
    DB ',', $2F, '?', $49, '@', $55, '^', $50, '_', $45, $5C, $59
    DB 0

; 38文字の水平区切り線を出力
PrintDashLine:
    LD A,' '
    CALL PutCh
    LD A,$50
    LD (CURATTR),A
    LD B,38
PDL_L:
    LD A,'-'
    CALL PutCh
    DJNZ PDL_L
    JP NewLine

; ---- 純正互換 QD ブート入口 ($EA0E) ----
    DS $EA0E - $, $FF
    ASSERT $ == $EA0E
EXT_QDBOOT:
    JP QdBootMenu

; 改行: カーソルを次の行頭へ
NewLine:
    PUSH AF
    PUSH HL
    PUSH DE
    PUSH BC
    LD HL,(CURSOR)
    LD DE,$D000
    XOR A
    SBC HL,DE               ; HL = オフセット
    LD B,0
NL_L:
    LD A,H
    OR A
    JR NZ,NL_SUB            ; HL >= 256 なら 40 以上確定
    LD A,L
    CP 40
    JR C,NL_DONE            ; HL < 40 で現在行が確定
NL_SUB:
    LD A,L
    SUB 40
    LD L,A
    JR NC,NL_NC
    DEC H
NL_NC:
    INC B
    JR NL_L
NL_DONE:
    INC B                   ; 次の行 (1-25)
    LD A,B
    CP 25
    JR C,NL_LOC
    CALL ScrollUp
    JR NL_ATTR
NL_LOC:
    LD HL,0
    LD DE,40
NL_MUL:
    ADD HL,DE
    DJNZ NL_MUL
    LD DE,$D000
    ADD HL,DE
    LD (CURSOR),HL
NL_ATTR:
    LD A,DEFATTR
    LD (CURATTR),A
    POP BC
    POP DE
    POP HL
    POP AF
    RET

; 1行上スクロール (24行分を1行上へコピーし最下行をクリア)
ScrollUp:
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD HL,$D028
    LD DE,$D000
    LD BC,960
    LDIR
    LD HL,$D3C0
    LD B,40
SU_C1:
    LD (HL),$00
    INC HL
    DJNZ SU_C1
    LD HL,$D828
    LD DE,$D800
    LD BC,960
    LDIR
    LD HL,$DBC0
    LD B,40
SU_C2:
    LD (HL),DEFATTR
    INC HL
    DJNZ SU_C2
    LD HL,$D3C0
    LD (CURSOR),HL
    POP HL
    POP DE
    POP BC
    POP AF
    RET

; 文字列出力: HL = ASCII 文字列 (0 終端, 13=改行, $10+attr=色変更)
PrintStr:
    LD A,(HL)
    OR A
    RET Z
    CP 13
    JR Z,PS_NL
    CP $10
    JR Z,PS_ATTR
    CALL PutCh
    INC HL
    JR PrintStr
PS_NL:
    CALL NewLine
    INC HL
    JR PrintStr
PS_ATTR:
    INC HL
    LD A,(HL)
    LD (CURATTR),A
    INC HL
    JR PrintStr

; 16進1桁出力 (A の下位4ビット)
PrintHexN:
    AND $0F
    CP 10
    JR C,PHN_D
    ADD A,'A'-10
    JR PHN_P
PHN_D:
    ADD A,'0'
PHN_P:
    CALL PutCh
    RET

; 16進2桁出力 (A)
PrintHex8:
    PUSH AF
    RRCA
    RRCA
    RRCA
    RRCA
    CALL PrintHexN
    POP AF
    CALL PrintHexN
    RET

; 16進4桁出力 (HL)
PrintHex16:
    PUSH HL
    LD A,H
    CALL PrintHex8
    LD A,L
    CALL PrintHex8
    POP HL
    RET

; " LOADING : <NAME>\r" 出力: HL = 名前先頭 (17B)
PrintLoadingName:
    PUSH HL
    LD HL,MSG_LOAD
    CALL PrintStr
    POP HL
    CALL PrintName
    JP NewLine

; (TMPW)==0 && (LD_EXEC)==0 なら ZF=1
IsZeroAddr:
    LD HL,(TMPW)
    LD A,H
    OR L
    RET NZ
    LD HL,(LD_EXEC)
    LD A,H
    OR L
    RET

; ファイル名出力: HL = 名前先頭 (17B, $0D 終端, ASCII)
PrintName:
    LD B,17
PN_L:
    LD A,(HL)
    CP $0D
    RET Z
    OR A
    RET Z
    CALL PutCh
    INC HL
    DJNZ PN_L
    RET

; ------------------------------------------------------------
; キーボード走査: 押されているキーの ASCII を A に返す (なし=0)
; 8255 Port A に列番号、Port B から行 (アクティブ Low) を読む
; ------------------------------------------------------------
ScanKey:
    PUSH BC
    PUSH HL                 ; HL は呼び出し側 (ReadLine 等) が保持するため保存
    PUSH DE                 ; DE も同様に保存 (E を作業用に使うため)
    LD C,0                  ; 列
SK_COL:
    LD A,C
    LD ($E000),A
    LD B,8                  ; 信号安定待ち (実機配慮)
SK_W:
    DJNZ SK_W
    LD A,($E001)
    CP $FF
    JR NZ,SK_HIT
    INC C
    LD A,C
    CP 9
    JR NZ,SK_COL
    XOR A
    POP DE
    POP HL
    POP BC
    RET
SK_HIT:
    LD E,A                  ; 読みバイトを E に退避 (A は比較で使うため)
    LD B,0                  ; 行
SK_ROW:
    SRL E
    JR NC,SK_FOUND          ; 0 ビット = 押下
    INC B
    LD A,B
    CP 8
    JR NZ,SK_ROW
    XOR A
    POP DE
    POP HL
    POP BC
    RET
SK_FOUND:
    LD A,C
    ADD A,A
    ADD A,A
    ADD A,A                 ; A = 列*8
    ADD A,B                 ; A = 列*8+行
    LD HL,KEYTBL
    LD D,0
    LD E,A
    ADD HL,DE
    LD A,(HL)
    POP DE
    POP HL
    POP BC
    RET
; ---- KEYTBL は $F9xx 領域へ移動 ----

; キー押し待ち (押して離すまで): A = ASCII
GetKey:
    CALL ScanKey
    OR A
    JR Z,GetKey
    LD B,A
GK_REL:
    CALL ScanKey
    OR A
    JR NZ,GK_REL
    LD A,B
    RET

; ------------------------------------------------------------
; メニュー (メディア無し / エラー時)
; ------------------------------------------------------------
MENU:
    CALL TrampRestore
    CALL CLS
    LD HL,MSG_BANNER
    CALL PrintStr
    LD HL,MSG_MENU1
    CALL PrintStr
    CALL PrintDashLine
    LD HL,MSG_MENU2
    CALL PrintStr
    CALL PrintDashLine
    CALL NewLine
    LD A,(ERRCODE)
    OR A
    JR Z,MENU_STS_OK
    CP $32
    JR Z,MENU_STS_NOM
    CP 1
    JR Z,MENU_STS_ABT
    LD HL,MSG_ERR
    CALL PrintStr
    LD A,(ERRCODE)
    CALL PrintHex8
    CALL NewLine
    JR MENU_CLR_ERR
MENU_STS_OK:
    LD HL,MSG_STS_OK
    CALL PrintStr
    JR MENU_K
MENU_STS_NOM:
    LD HL,MSG_STS_NOM
    CALL PrintStr
    JR MENU_CLR_ERR
MENU_STS_ABT:
    LD HL,MSG_STS_ABT
    CALL PrintStr
MENU_CLR_ERR:
    XOR A
    LD (ERRCODE),A
MENU_K:
    CALL GetKey
    CP 'F'
    JR Z,MENU_F
    CP 'Q'
    JR Z,MENU_Q
    CP 'C'
    JR Z,MENU_C
    CP 'M'
    JP Z,CMDLP
    JR MENU_K
MENU_F:
    CALL FdBoot
    JR MENU
MENU_Q:
    CALL QdBoot
    JR MENU
MENU_C:
    CALL CmtBoot
    JR MENU

; ------------------------------------------------------------
; コマンドループ ($E804 の実体)
; H/J/Q/QD/QF/QS/F/L/S/V/EB/ES/D/M/X
; ------------------------------------------------------------
CMDLP:
    DI
    LD SP,$10F0
    CALL TrampRestore
    CALL NewLine
    LD A,$50
    LD (CURATTR),A
    LD A,'*'
    CALL PutCh
    LD A,DEFATTR
    LD (CURATTR),A
    LD A,' '
    CALL PutCh
    CALL ReadLine           ; INBUF に1行 (0終端)
    LD A,(INBUF)
    OR A
    JR Z,CMDLP
    CP 'H'
    JP Z,CMD_H
    CP 'J'
    JR Z,CMD_J
    CP 'Q'
    JR Z,CMD_Q_SW
    CP 'F'
    JR Z,CMD_F
    CP 'L'
    JR Z,CMD_L
    CP 'E'
    JP Z,CMD_E_SW
    CP 'S'
    JP Z,CMD_S
    CP 'V'
    JP Z,CMD_V
    CP 'D'
    JR Z,CMD_D
    CP 'M'
    JP Z,CMD_M
    CP 'X'
    JP Z,MENU
    JR CMDLP
CMD_J:
    CALL ParseHex
    JR C,CMDLP
    LD HL,(TMPW)
    JP (HL)
CMD_Q_SW:
    LD A,(INBUF+1)
    CP 'D'
    JP Z,CMD_QD
    CP 'F'
    JP Z,CMD_QF
    CP 'S'
    JP Z,CMD_QS
    OR A
    JR Z,CMD_Q
    CP ' '
    JP NZ,CMDLP
CMD_Q:
    CALL QdBoot
    JP CMDLP
CMD_F:
    CALL FdBoot
    JP CMDLP
CMD_L:
    CALL CmtBoot
    JP CMDLP
CMD_D:
    CALL ParseHex
    JR NC,CMD_D_GO
    LD HL,(DMPPTR)
    JR CMD_D_ST
CMD_D_GO:
    LD HL,(TMPW)
CMD_D_ST:
    LD B,8                  ; 8行 × 8バイト HEX+ASCII
CMD_D_L:
    PUSH BC
    PUSH HL
    CALL PrintAddrColon
    POP HL
    PUSH HL                 ; ASCII 列用に開始アドレスを再保存
    LD C,8
CMD_D_B:
    LD A,(HL)
    INC HL
    PUSH HL
    CALL PrintHex8
    LD A,' '
    CALL PutCh
    POP HL
    DEC C
    JR NZ,CMD_D_B
    POP HL
    LD C,8
CMD_D_A:
    LD A,(HL)
    INC HL
    CP ' '
    JR C,CMD_D_DOT
    CP $7F
    JR C,CMD_D_CH
CMD_D_DOT:
    LD A,'.'
CMD_D_CH:
    CALL PutCh
    DEC C
    JR NZ,CMD_D_A
    POP BC
    DJNZ CMD_D_L
    LD (DMPPTR),HL
    JP CMDLP

; 1行入力: INBUF へ、エコー付き。CR で確定、BS で1字削除
ReadLine:
    LD HL,INBUF
RL_L:
    CALL GetKey
    CP 13
    JR Z,RL_DONE
    CP 8
    JR Z,RL_BS
    CP ' '
    JR C,RL_L               ; 制御文字は無視
    LD C,A
    LD A,L
    CP (INBUF+$28) & $FF    ; 40字まで
    JR NC,RL_L
    LD A,C
    LD (HL),A
    INC HL
    CALL PutCh
    JR RL_L
RL_BS:
    LD A,L
    CP INBUF & $FF
    JR Z,RL_L
    DEC HL
    PUSH HL
    LD HL,(CURSOR)
    DEC HL
    LD (CURSOR),HL
    LD (HL),$00             ; 表示コードの空白で消す
    POP HL
    JR RL_L
RL_DONE:
    LD (HL),0
    CALL NewLine
    RET

; INBUF から16進数を解析 → TMPW。数字が無ければ CF=1
ParseHex0:
    LD HL,INBUF
    JR PH_GO
ParseHex:
    LD HL,INBUF+1
PH_GO:
    LD DE,0
    LD B,0                  ; 桁数
PH_L:
    LD A,(HL)
    OR A
    JR Z,PH_END
    CP ' '
    JR Z,PH_SK
    CALL HexVal
    JR C,PH_END
    EX DE,HL
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    ADD HL,HL
    OR L
    LD L,A
    EX DE,HL
    INC B
PH_SK:
    INC HL
    JR PH_L
PH_END:
    LD A,B
    OR A
    JR Z,PH_ERR
    LD (TMPW),DE
    OR A
    RET
PH_ERR:
    SCF
    RET

; 16進文字 (A) → 値。範囲外は CF=1
HexVal:
    CP '0'
    JR C,HV_ERR
    CP '9'+1
    JR C,HV_NUM
    CP 'A'
    JR C,HV_ERR
    CP 'F'+1
    JR NC,HV_ERR
    SUB 'A'-10
    RET
HV_NUM:
    SUB '0'
    RET
HV_ERR:
    SCF
    RET

; ------------------------------------------------------------
; CMOS RAM ボード (MZ-1R12: $F8-$FA) プローブ・シーク
; ------------------------------------------------------------
CMOS_SIG:
    DB "R12C&B"
CmosProbe:
    IN A,($F8)              ; アドレスカウンタ=0、実装時 $00
    LD B,A
    IN A,($AB)
    AND B
    CP $FF
    RET                     ; ZF=1 で不在
CmosSeek:                   ; HL = 15bit CMOS オフセット
    LD A,H
    OUT ($F8),A
    LD A,L
    OUT ($F9),A
    RET
CmosBoot:
    JP CmosBootBody

QdBootMenu:
    CALL QdBoot
    JP MENU

MSG_BANNER:
    DB $10,$05
    INCLUDE "version.inc"
    DB 13,0
MSG_MENU1:
    DB " ",$10,$60,"BOOT MENU",$10,$50,"  -  SELECT DEVICE",13,0
MSG_MENU2:
    DB 13
    DB " ",$10,$06," F ",$10,$70,"  FLOPPY DISK",13,13
    DB " ",$10,$06," Q ",$10,$70,"  QUICK DISK",13,13
    DB " ",$10,$06," C ",$10,$70,"  CASSETTE TAPE",13,13
    DB " ",$10,$06," M ",$10,$70,"  SYSTEM MONITOR",13,13,0
MSG_LOAD:
    DB " ",$10,$50,"LOADING : ",$10,$60,0
MSG_ERR:
    DB " ",$10,$72," ERROR ",$10,$70," CODE ",$10,$60,0
MSG_STS_OK:
    DB " ",$10,$50,"STATUS : ",$10,$40,"READY",13,0
MSG_STS_NOM:
    DB " ",$10,$50,"STATUS : ",$10,$60,"NO BOOT MEDIA",13,0
CMD_E_SW:
    LD A,(INBUF+1)
    CP 'B'
    JR NZ,CESW_2
    CALL CmosBoot
    JP C,CMD_DONE_ERR
    JP CMDLP
CESW_2:
    CP 'S'
    JP NZ,CMDLP
CMD_ES:
    CALL CmosProbe
    JR NZ,CES_OKP
    LD A,$32
    JP CMD_DONE_ERR
CES_OKP:
    LD HL,MSG_CMT_WAIT
    CALL PrintStr
    LD HL,IBUFE
    LD BC,128
    CALL $0027
    JP C,CSV_ERR
    LD HL,IBUFE+1
    CALL PrintLoadingName
    LD HL,(IBUFE+$12)
    CALL CheckCmosSz
    JR NC,CES_RD
    LD A,$28
    JP CMD_DONE_ERR
CES_RD:
    LD HL,$1200
    LD BC,(IBUFE+$12)
    CALL $002A
    JP C,CSV_ERR
    LD HL,CMOS_SIG
    LD DE,QDSCR
    LD BC,6
    LDIR
    LD HL,IBUFE+$12
    LD BC,6
    LDIR
    LD HL,IBUFE+1
    LD BC,16
    LDIR
    LD HL,$1200
    LD BC,(IBUFE+$12)
    LD DE,0
CES_SUM:
    LD A,(HL)
    ADD A,E
    LD E,A
    JR NC,CES_SNC
    INC D
CES_SNC:
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,CES_SUM
    LD (QDSCR+28),DE
    XOR A
    LD (QDSCR+30),A
    LD (QDSCR+31),A
    LD HL,0
    CALL CmosSeek
    LD HL,QDSCR
    LD BC,32
    CALL CmosOutBlk
    LD HL,$1200
    LD BC,(IBUFE+$12)
    CALL CmosOutBlk
    JP CMD_DONE_OK
; ------------------------------------------------------------
; 純正互換 内部エントリピン留め領域 ($EEFB, $EF11 - $F31F)
; 空きギャップへモニタ補助関数・メッセージ・QD書込みを配置
; ------------------------------------------------------------
    DS $EEFB - $, $FF
    ASSERT $ == $EEFB
    DB "LOADING ",$0D      ; $EEFB: RST $18 (DE=$EEFB) 向け互換文字列

    DS $EF11 - $, $FF
    ASSERT $ == $EF11
    CALL $F318              ; $CD $18 $F3 ($F3 high byte at $EF13)
    LD DE,IBUFE             ; $11 $F0 $10 ($11 at $EF14 -> signature $F3 $11)
    CALL QdRdInfoToDE       ; 情報ブロックを IBUFE へ読み込み (HDPT=1)
    JP C,MENU
    ASSERT $ == $EF1D
    JP QbFromIbufeWrap      ; $EF1D: IBUFE ($10F0) 既読状態からロード＆実行

CMD_H:
    LD HL,MSG_HELP
    CALL PrintStr
    JP CMDLP

MSG_CMT_WAIT:
    DB " ",$10,$50,"PLAY CMT  [SHIFT+BREAK]",13,0
MSG_HELP:
    DB " H J Q QD QF QS F L S V EB ES D M X",13,0
MSG_NOFILE:
    DB " 0 FILES",13,0
MSG_OK:
    DB " OK",13,0

    DS $EF7A - $, $FF
    ASSERT $ == $EF7A
    XOR A                   ; $AF $32 シグネチャを $EF7A に配置
    LD (ERRCODE),A
    RET

; ---- $EF7F-$EFAD 空き領域 (47B, PrintErrHex+MSG_PR_*=46B) ----
PrintErrHex:
    PUSH AF
    LD HL,MSG_ERR
    CALL PrintStr
    POP AF
    CALL PrintHex8
    JP NewLine

MSG_PR_NAME:
    DB " NAME: ",0
MSG_PR_ST:
    DB " START: ",0
MSG_PR_EN:
    DB " END: ",0
MSG_PR_EX:
    DB " EXEC: ",0

    DS $EFAE - $, $FF
    ASSERT $ == $EFAE
    CALL $EFB5              ; QD Ready 確認 (CF=0)
    RET C
    LD A,$0D
    RET

    ASSERT $ == $EFB5
    XOR A                   ; $AF $32 シグネチャを $EFB5 に配置
    LD (QDPB),A
    INC A
    LD (QDPA),A
    JP QDIO

; ---- $EFC1-$F2BA 空き領域 (762B) ----
; CMT ブート: IPL $0027 (LOAD1) + $002A (LOAD2) を使用
CmtBoot:
    CALL TrampRestore
    LD HL,MSG_CMT_WAIT
    CALL PrintStr
    LD HL,IBUFE
    LD BC,128
    CALL $0027              ; LOAD1
    JP C,CB_ERR
    LD HL,(IBUFE+$12)       ; サイズ
    LD A,H
    OR L
    JP Z,CB_BAD
    LD (LD_SIZE),HL
    LD HL,IBUFE+1
    CALL PrintLoadingName
    LD HL,(IBUFE+$14)
    LD (TMPW),HL            ; ロードアドレス
    LD HL,(IBUFE+$16)
    LD (LD_EXEC),HL         ; 実行アドレス
    ; 直接ロード判定: TMPW >= $1200 かつ TMPW + LD_SIZE <= $D000
    LD A,(TMPW+1)
    CP $12
    JR C,CB_STG
    LD HL,(TMPW)
    LD BC,(LD_SIZE)
    ADD HL,BC
    JR C,CB_STG
    LD A,H
    CP $D0
    JR C,CB_DIR
    JR NZ,CB_STG
    LD A,L
    OR A
    JR NZ,CB_STG
CB_DIR:
    LD HL,(TMPW)
    LD BC,(LD_SIZE)
    CALL $002A              ; LOAD2 直接
    JP C,CB_ERR
    XOR A
    LD (LD_FLG),A
    JP QB_GO
CB_STG:
    ; ステージング判定: LD_SIZE <= $BE00 ($1200-$CFFF に収まるか)
    LD HL,(LD_SIZE)
    LD A,H
    CP $BF
    JP NC,CB_BAD
    CP $BE
    JR NZ,CB_STG_OK
    LD A,L
    OR A
    JP NZ,CB_BAD
CB_STG_OK:
    LD HL,$1200
    LD BC,(LD_SIZE)
    CALL $002A              ; LOAD2 → $1200
    JP C,CB_ERR
CB_POST:
    ; $0000 特例 (load=0 && exec=0)
    CALL IsZeroAddr
    JP Z,QB_PLAIN
    CALL CalcLdFlg
    RRA
    JR NC,CB_CP
    OUT ($E0),A
CB_CP:
    LD HL,(TMPW)
    LD BC,(LD_SIZE)
    CALL TouchD000
    PUSH AF
    LD HL,$1200
    LD DE,(TMPW)
    LD BC,(LD_SIZE)
    POP AF
    JR C,CB_HI
    LDIR
    JP QB_GO2
CB_HI:
    CALL TRAMP
    JP QB_GO2

; HL..+BC が $D000 以上に触れるか (または 16bit キャリー) → CF=1 (CF=0 で $D000 未満)
TouchD000:
    ADD HL,BC
    RET C
    LD A,H
    CP $D0
    JR C,TD_NO
    JR NZ,TD_YES
    LD A,L
    OR A
    JR NZ,TD_YES
TD_NO:
    OR A
    RET
TD_YES:
    SCF
    RET
CB_BAD:
    LD A,2
CB_ERR:
    LD (ERRCODE),A
    SCF
    RET

; ---- モニタ追加コマンド (QD / QS / S / V + メタ入力共通部) ----
CMD_QD:
    LD A,5
    LD (QDPA),A
    CALL QDIO
    LD A,1
    LD (QDPA),A
    XOR A
    LD (QDPB),A
    CALL QDIO
    JP C,CMD_DONE_ERR
CQD_GO:
    CALL NewLine
    XOR A
    LD (QB_PEND),A          ; ファイル数カウンタ
CQD_L:
    LD A,3
    LD (QDPA),A
    XOR A
    LD (QDPB),A
    LD HL,IBUFE
    LD (QDPC),HL
    CALL QDIO
    JR C,CQD_END
    LD A,(QB_PEND)
    INC A
    LD (QB_PEND),A
    LD A,(IBUFE)
    CALL PrintHex8
    LD A,' '
    CALL PutCh
    LD HL,IBUFE+1
    CALL PrintName
    LD A,' '
    CALL PutCh
    LD HL,(IBUFE+$16)
    CALL PrintHex16
    LD A,' '
    CALL PutCh
    LD HL,(IBUFE+$14)
    CALL PrintHex16
    CALL NewLine
    JR CQD_L
CQD_END:
    CP $28
    JP NZ,CMD_DONE_ERR
    LD A,(QB_PEND)
    OR A
    JP NZ,CMDLP
    LD HL,MSG_NOFILE
    CALL PrintStr
    JP CMDLP

; メタ情報対話入力: IBUFE を 0 初期化し NAME / START / END / EXEC を設定
; 出力: TMPW/LD_ORG=START, LD_SIZE=SIZE, LD_EXEC=EXEC, IBUFE+$00=$01, +$01..+$11=$0D終端名前
; 失敗(未入力/数値不正/END<START)で CF=1
PromptFileMeta:
    LD HL,IBUFE
    LD B,128
PFM_Z:
    LD (HL),0
    INC HL
    DJNZ PFM_Z
    LD A,$01
    LD (IBUFE),A
    LD HL,IBUFE+1
    LD B,17
PFM_CR:
    LD (HL),$0D
    INC HL
    DJNZ PFM_CR
    LD HL,MSG_PR_NAME
    CALL PrintStr
    CALL ReadLine
    LD HL,INBUF
    LD DE,IBUFE+1
    LD B,16
PFM_NM:
    LD A,(HL)
    OR A
    JR Z,PFM_ST
    LD (DE),A
    INC HL
    INC DE
    DJNZ PFM_NM
AskHex:
    CALL PrintStr
    CALL ReadLine
    JP ParseHex0
PFM_ST:
    LD HL,MSG_PR_ST
    CALL AskHex
    RET C
    LD HL,(TMPW)
    LD (LD_ORG),HL
    LD HL,MSG_PR_EN
    CALL AskHex
    RET C
    LD HL,(TMPW)
    LD DE,(LD_ORG)
    OR A
    SBC HL,DE
    RET C                   ; END < START
    INC HL
    LD A,H
    OR L
    JR NZ,PFM_SZ
    SCF
    RET
PFM_SZ:
    LD (LD_SIZE),HL
    LD HL,MSG_PR_EX
    CALL AskHex
    RET C
    LD HL,(TMPW)
    LD (LD_EXEC),HL
    OR A
    RET

CMD_QS:
    CALL PromptFileMeta
    JP C,CMDLP
    LD HL,(LD_SIZE)
    LD (IBUFE+$14),HL
    LD HL,(LD_ORG)
    LD (IBUFE+$16),HL
    LD HL,(LD_EXEC)
    LD (IBUFE+$18),HL
    LD A,4
    LD (QDPA),A
    LD (QDPB),A
    LD HL,IBUFE
    LD (QDPC),HL
    LD HL,(LD_ORG)
    LD (QDPG),HL
    LD HL,(LD_SIZE)
    LD (QDPI),HL
    CALL QDIO
    JP C,CMD_DONE_ERR
    JP CMD_DONE_OK

CMD_S:
    CALL PromptFileMeta
    JP C,CMDLP
    LD HL,(LD_SIZE)
    LD (IBUFE+$12),HL
    LD HL,(LD_ORG)
    LD (IBUFE+$14),HL
    LD HL,(LD_EXEC)
    LD (IBUFE+$16),HL
    LD HL,MSG_REC
    CALL PrintStr
    LD HL,IBUFE
    LD BC,128
    CALL $0021              ; SAVE1
    JR C,CSV_ERR
    LD HL,(LD_ORG)
    LD BC,(LD_SIZE)
    CALL StageCmtHi         ; $D000 以降含む場合は $C000 へ中継
    JR C,CMD_DONE_ERR
    CALL $0024              ; SAVE2
    JR C,CSV_ERR
    JR CMD_DONE_OK

CMD_V:
    LD HL,MSG_CMT_WAIT
    CALL PrintStr
    LD HL,IBUFE
    LD BC,128
    CALL $0027              ; LOAD1
    JR C,CSV_ERR
    LD HL,IBUFE+1
    CALL PrintLoadingName
    LD HL,(IBUFE+$14)
    LD (LD_ORG),HL
    LD BC,(IBUFE+$12)
    LD (LD_SIZE),BC
    CALL StageCmtHi
    JP C,CMD_DONE_ERR
    CALL $002D              ; VRFY
    JR C,CSV_ERR
    JR CMD_DONE_OK
CSV_ERR:
    CP 1
    JR NZ,CMD_DONE_ERR
    LD HL,MSG_STS_ABT
    CALL PrintStr
    JP CMDLP
CMD_DONE_ERR:
    CALL PrintErrHex
    JP CMDLP
CMD_DONE_OK:
    LD HL,MSG_OK
    CALL PrintStr
    JP CMDLP

CMD_QF:
    LD HL,MSG_FMT_ASK
    CALL PrintStr
    CALL GetKey
    CALL PutCh
    CALL NewLine
    CP 'Y'
    JP NZ,CMDLP
    LD A,2
    LD (QDPA),A
    CALL QDIO
    JP C,CMD_DONE_ERR
    JP CMD_DONE_OK

CMD_M:
    CALL ParseHex
    JP C,CMDLP
    LD HL,(TMPW)
CM_L:
    CALL PrintAddrColon
    LD A,(HL)
    CALL PrintHex8
    LD A,' '
    CALL PutCh
    PUSH HL
    CALL ReadLine
    POP HL
    LD A,(INBUF)
    OR A
    JR Z,CM_NXT
    CP '.'
    JP Z,CMDLP
    PUSH HL
    CALL ParseHex0
    POP HL
    JR C,CM_L
    LD A,(TMPW)
    LD (HL),A
CM_NXT:
    INC HL
    JR CM_L

StageCmtHi:
    PUSH HL
    CALL TouchD000
    POP HL
    JR NC,SCH_OK
    LD A,B
    CP $10
    JR C,SCH_DO
    JR NZ,SCH_ERR
    LD A,C
    OR A
    JR Z,SCH_DO
SCH_ERR:
    LD A,$28
    SCF
    RET
SCH_DO:
    LD DE,FDSEC
    PUSH BC
    CALL TRAMP
    POP BC
    LD HL,FDSEC
SCH_OK:
    OR A
    RET

    DS $F2BB - $, $FF
    ASSERT $ == $F2BB
    LD (ERRCODE),A
    JP MENU

MSG_STS_ABT:
    DB " ",$10,$50,"STATUS : ",$10,$60,"CMT ABORTED",13,0
MSG_REC:
    DB " SAVING CMT...",13,0
MSG_FMT_ASK:
    DB " FORMAT QD: (Y/N) ",0

CheckCmosSz:                ; 0 < HL < $7FE1 → CF=0 (有効), それ以外 CF=1
    LD A,H
    OR L
    JR Z,CCS_NG
    LD DE,$7FE1
    OR A
    SBC HL,DE
    CCF
    RET
CCS_NG:
    SCF
    RET

QdStartRead:
    CALL QdSioInit
    CALL QdMotorOn
    JP QdRdBlkFile

    DS $F318 - $, $FF
    ASSERT $ == $F318
    LD A,5
    LD (QDPA),A
    JP QDIO

; ------------------------------------------------------------
; QD ブート: 先頭ファイルをロードして実行する。
; 失敗時は CF=1 で戻る (ERRCODE 設定済み)。成功時は戻らない。
; ------------------------------------------------------------
QdBoot:
    DI
    CALL TrampRestore
    ; QDIO cmd05: ヘッダポイントクリア
    LD A,5
    LD (QDPA),A
    CALL QDIO
    ; QDIO cmd01: Ready 確認
    LD A,1
    LD (QDPA),A
    XOR A
    LD (QDPB),A
    CALL QDIO
    JP C,QB_FAIL
    ; QDIO cmd03 (QDPB=0): 情報ブロック → IBUFE (HDPT は 0->1 に進む)
    LD DE,IBUFE
    CALL QdRdInfoToDE
    JP C,QB_FAIL
    ; "LOADING: 名前" 表示 (QdBoot 直接起動時のみ)
    LD HL,IBUFE+1
    CALL PrintLoadingName
QbFromIbufe:
    DI
    ; 情報ブロック解析
    LD HL,(IBUFE+$14)       ; サイズ
    LD A,H
    OR L
    JP Z,QB_BAD             ; サイズ 0 は起動対象でない
    LD (LD_SIZE),HL
    ; ロード/実行アドレス
    LD HL,(IBUFE+$16)
    LD (TMPW),HL            ; TMPW = ロードアドレス
    LD HL,(IBUFE+$18)
    LD (LD_EXEC),HL
    ; BSD ファイルは QDIO のデータ読みを使う
    LD A,(IBUFE)
    CP $03
    JP Z,QB_BSD
    ; $0000 特例か?
    CALL IsZeroAddr
    JR NZ,QB_NORM
    ; ---- $0000 特例 (KB 02 §1.2): $1200 へロード ----
    LD A,$02
    LD (LD_FLG),A           ; bit1: $0000 特例
    LD HL,$1200
    CALL QdLoadData
    JP C,QB_FAIL
    ; サイズが大きくステージングが $D000 を跨いだ場合は ZGO 経由
QB_STG0:
    LD HL,(LD_SIZE)
    LD A,H
    CP $BF
    JR NC,QB_ZGO            ; サイズ >= $BF00 → 跨ぎ確定
    CP $BE
    JR NZ,QB_PLAIN          ; サイズ < $BE00 → 跨がない
    LD A,L
    OR A
    JR NZ,QB_ZGO            ; サイズ > $BE00 → 跨ぎ
QB_PLAIN:
    ; OUT ($E0) → $1200 から $0000 へコピー → JP $0000
    XOR A
    OUT ($E0),A
    LD HL,$1200
    LD DE,$0000
    LD BC,(LD_SIZE)
    LDIR
    JP $0000
QB_ZGO:
    XOR A
    OUT ($E0),A
    LD HL,$1200
    LD DE,$0000
    LD BC,(LD_SIZE)
    JP ZGO                  ; RAM スタブ: E1 → LDIR → JP $0000
QB_NORM:
    CALL CalcLdFlg
    LD HL,(TMPW)            ; ロードアドレス < $1000 ならロード前にも RAM 切替
    LD A,H
    CP $10
    JR NC,QB_NOLO
    OUT ($E0),A
QB_NOLO:
    CALL QdLoadData
    JP C,QB_FAIL
    JR QB_GO
; ロード先 (TMPW) または実行先 (LD_EXEC) < $1000 なら LD_FLG=1、さもなければ 0
CalcLdFlg:
    LD HL,(LD_EXEC)
    LD A,H
    CP $10
    JR C,CLF_Y
    LD HL,(TMPW)
    LD A,H
    CP $10
    LD A,$00
    JR NC,CLF_S
CLF_Y:
    LD A,$01
CLF_S:
    LD (LD_FLG),A
    RET
QbFromIbufeWrap:
    CALL PrintNameIpl
    CALL QbFromIbufe
    JP MENU
QB_GO:
    ; 終了処理: 必要なら E0、全RAM化 (JMPGO) して実行アドレスへ
    LD A,(LD_FLG)
    RRA                     ; bit0 → CF
    JR NC,QB_GO2
    OUT ($E0),A
QB_GO2:
    LD HL,(LD_EXEC)
    LD A,H
    CP $D0
    EI                      ; 純正同様 IFF1=1 で起動先へ引き渡す (COLD の ch2=43200 により定常タイマ INT は抑止)
    JR NC,QB_GO3            ; 実行先が高域 RAM → JMPGO で E1 切替
    JP (HL)                 ; 低域: 高域=VRAM/EXT の現マッピングのまま実行
QB_GO3:
    JP JMPGO
QB_BSD:
    CALL IsZeroAddr
    JR NZ,QB_B_NORM
    LD A,2
    LD (LD_FLG),A
    LD HL,$1200
    JR QB_B_GO
QB_B_NORM:
    LD HL,(TMPW)
    LD DE,(LD_SIZE)
    ADD HL,DE
    JR C,QB_BAD
    LD A,H
    CP $D0
    JR NC,QB_BAD            ; $D000 跨ぎは未対応
    LD HL,(TMPW)
QB_B_GO:
    ; QDIO cmd03 (QDPB=1): データ読み → HL
    LD (QDPC),HL
    LD A,3
    LD (QDPA),A
    LD A,1
    LD (QDPB),A
    CALL QDIO
    JR C,QB_FAIL
    LD A,(LD_FLG)
    AND $02
    JP NZ,QB_STG0
    CALL CalcLdFlg
    JR QB_GO
QB_BAD:
    LD A,$28
QB_FAIL:
    LD (ERRCODE),A
    SCF
    RET

QdRdInfoToDE:               ; DI + 情報ブロック読込 → (DE)
    DI
    LD (QDPC),DE
    CALL TrampRestore
    LD A,3
    LD (QDPA),A
    XOR A
    LD (QDPB),A
    CALL QDIO
    RET NC
    LD (ERRCODE),A
    RET

; ------------------------------------------------------------
; QD データ本体のロード (ブート専用経路)
; 入力: HL = 格納先。情報ブロックは読み直して読み捨てる。
; $D000 を跨ぐ場合は継続スタブへ引き継ぐ (戻らない)。
; 成功: CF=0 / 失敗: CF=1, A=エラーコード
; ------------------------------------------------------------
QdLoadData:
    LD (LD_DEST),HL
    LD (LD_ORG),HL          ; CRC 後計算用に開始アドレスを保持
    CALL QdStartRead
    JP C,QLD_ERR
    ; HDPT 番目のブロックまで先頭から読み捨てる (HDPT=1 なら情報ブロック 0 のみ捨てる)
    LD A,(HDPT)
    LD HL,QW_CNT
    CP (HL)
    JP NC,QLD_NF
    LD B,A
    CALL QdSkipN
    JP C,QLD_ERR
QLD_HDR:
    ; データブロックのヘッダを読む (フラグ/サイズ/CRC 初期化)
    ; 戻り: BC = ペイロードサイズ, QW_FLAG = フラグ
    CALL QdRdBlkHdr
    JP C,QLD_ERR
    LD A,(QW_FLAG)
    CP 5                    ; OBJ データブロック
    JP NZ,QLD_NF
    PUSH BC
    POP DE                  ; DE = 残りバイト数
    LD HL,(LD_DEST)
QLD_L:
    LD A,D
    OR E
    JR Z,QLD_CRC
    ; 宛先が $D000 以上ならバッファ経由のチャンク読みへ
    LD A,H
    CP $D0
    JR NC,QLD_CHUNKED
    CALL QdReadByte
    JP C,QLD_TO
    LD (HL),A               ; CRC は受信後にまとめて計算する (高速ループ)
    INC HL
    DEC DE
    JR QLD_L
QLD_CHUNKED:
    ; HL=宛先 ($D000 以上), DE=残りバイト数。
    ; $C000 バッファに最大 256B ずつ読み、TRAMP で高域 RAM へ移す。
    LD (LD_DEST),HL
    LD (LD_LEFT),DE
QLD_CH_L:
    LD HL,(LD_LEFT)
    LD A,H
    OR L
    JR Z,QLD_CRC
    LD A,H
    OR A
    JR NZ,QLD_CH_F
    LD B,0
    LD C,L                  ; チャンク = 残り (1..255)
    JR QLD_CH_B
QLD_CH_F:
    LD BC,256               ; チャンク = 256
QLD_CH_B:
    PUSH BC                 ; チャンク長を保存
    LD HL,FDSEC             ; $C000 バッファを流用
QLD_CH_F2:
    CALL QdReadByte
    JR C,QLD_CH_EP
    LD (HL),A               ; CRC は後計算
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,QLD_CH_F2
    POP BC
    PUSH BC
    LD HL,FDSEC
    LD DE,(LD_DEST)
    CALL TRAMP              ; E1 → LDIR → E3 → RET (DE は次位置へ)
    LD (LD_DEST),DE
    POP BC
    LD HL,(LD_LEFT)
    XOR A
    SBC HL,BC
    LD (LD_LEFT),HL
    JR QLD_CH_L
QLD_CH_EP:
    POP BC
    JP QLD_TO
QLD_CRC:
    ; 受信 CRC (2バイト) を控え、データ範囲の CRC を後計算して照合する。
    CALL QdReadCrcPair
    JP C,QLD_ERR2
    LD HL,(LD_ORG)
    LD DE,(QW_SIZE)
QLD_CP_L:
    LD A,D
    OR E
    JR Z,QLD_CMP
    LD A,H
    CP $D0
    JR NC,QLD_CP_HI
    LD A,(HL)
    CALL QdCrcByte
    INC HL
    DEC DE
    JR QLD_CP_L
QLD_CP_HI:
    ; 高域: $C000 へ戻しコピーしながら n = min(残り, 256)
    LD (CRCPTR),HL
    LD B,D
    LD C,E
    LD A,B
    OR A
    JR Z,QLD_CP_N2          ; 残り < 256 → n = 残り (BC)
    LD BC,256
QLD_CP_N2:
    PUSH BC
    PUSH DE
    LD DE,FDSEC
    CALL TRAMP              ; E1 → LDIR → E3 → RET
    POP DE
    POP BC
    PUSH BC
    PUSH DE
    LD HL,FDSEC
    CALL QdCrcRangeS
    POP DE
    POP BC
    LD HL,(CRCPTR)
    ADD HL,BC
    EX DE,HL
    OR A
    SBC HL,BC
    EX DE,HL
    JR QLD_CP_L
QLD_CMP:
    CALL QdCrcCheck         ; 不一致なら CF=1, A=$29
    JP C,QLD_ERR2
    CALL QdMotorOff
    OR A
    RET
QLD_NF:
    LD A,$28
    JR QLD_ERR2
QLD_TO:
    LD A,$28
    JR QLD_ERR2
QLD_ERR:
    ; A は下位ルーチンのエラーコード
QLD_ERR2:
    PUSH AF
    CALL QdMotorOff
    POP AF
    SCF
    RET

; ------------------------------------------------------------
; FD ブート (MZ-1E05 / MB8876)
; 失敗時は CF=1 で戻る (ERRCODE 設定済み)。成功時は戻らない。
; レジスタ規約: FDC レジスタは読み書きとも反転する。
; ------------------------------------------------------------
FdBoot:
    CALL TrampRestore
    LD A,$FF
    LD (FDCYL),A            ; シリンダ位置不明
    ; --- 存在プローブ: トラックレジスタへ $A5 (論理値) ---
    LD A,$5A                ; ~$A5
    OUT ($D9),A
    IN A,($D9)
    XOR $FF
    CP $A5
    JP NZ,FB_NOFD
    ; --- モータ ON (ドライブ0選択 + ラッチ) ---
    LD A,$84
    OUT ($DC),A
    ; スピンアップ待ち (モータラッチ約0.56s + 余裕: 約1.3s)
    LD B,3
FB_SPIN:
    PUSH BC
    LD BC,60000
    CALL DELAY
    POP BC
    DJNZ FB_SPIN
    ; NotReady が立っていればディスク無し
    IN A,($D8)
    XOR $FF
    AND $80
    JP NZ,FB_NODISK
    ; --- リストア (トラック0へ) ---
    LD A,$F7                ; ~$08 Restore
    OUT ($D8),A
    CALL FdWaitBusy
    JP C,FB_ERRT
    XOR A
    LD (FDCYL),A
    ; --- 論理セクタ0 (IPL レコード) を読む ---
    LD HL,0
    LD (LD_LSEC),HL
    CALL FdReadLsec
    JP C,FB_ERRT
    ; --- レコード解析 (QD 情報ブロックと同オフセット) ---
    LD A,(FDSEC)
    OR A
    JP Z,FB_BAD
    CP $FF
    JP Z,FB_BAD
    LD HL,(FDSEC+$14)
    LD A,H
    OR L
    JP Z,FB_BAD
    LD (LD_SIZE),HL
    LD HL,(FDSEC+$16)
    LD (TMPW),HL            ; ロードアドレス
    LD HL,(FDSEC+$18)
    LD (LD_EXEC),HL
    LD HL,(FDSEC+$1E)
    LD (LD_LSEC),HL         ; 開始論理セクタ
    LD HL,FDSEC+1
    CALL PrintLoadingName
    ; $0000 特例か?
    CALL IsZeroAddr
    JR NZ,FB_NORM
    LD A,$02
    LD (LD_FLG),A
    LD HL,$1200             ; ステージング先
    JR FB_LOOP
FB_NORM:
    CALL CalcLdFlg
    LD HL,(TMPW)
FB_LOOP:
    LD (LD_DEST),HL
    LD HL,(LD_SIZE)
    LD (LD_LEFT),HL
FB_L:
    LD HL,(LD_LEFT)
    LD A,H
    OR L
    JR Z,FB_DONE
    CALL FdReadLsec         ; 論理セクタ LD_LSEC → FDSEC
    JR C,FB_ERRT
    ; 今回のコピー数 BC = min(256, LD_LEFT), LD_LEFT -= BC
    LD HL,(LD_LEFT)
    LD A,H
    OR A
    JR NZ,FB_S256
    LD B,0
    LD C,L
    LD HL,0
    JR FB_CPGO
FB_S256:
    DEC H
    LD BC,256
FB_CPGO:
    LD (LD_LEFT),HL
    LD HL,FDSEC
    LD DE,(LD_DEST)
FD_CPY:
    LD A,D
    CP $D0
    JR NC,FD_CHI
    LD A,(HL)
    LD (DE),A
    JR FD_CNXT
FD_CHI:
    PUSH BC
    LD B,(HL)
    EX DE,HL
    CALL POKE_HI
    EX DE,HL
    POP BC
FD_CNXT:
    INC HL
    INC DE
    DEC BC
    LD A,B
    OR C
    JR NZ,FD_CPY
    LD (LD_DEST),DE
    LD HL,(LD_LSEC)
    INC HL
    LD (LD_LSEC),HL
    JR FB_L
FB_DONE:
    ; モータ OFF
    LD A,$04
    OUT ($DC),A
    ; $0000 特例 / 通常終了は QdBoot と共通経路へ
    LD A,(LD_FLG)
    AND $02
    JP NZ,QB_STG0
    JP QB_GO
FB_NODISK:
    LD A,$32
    JR FB_FAIL
FB_NOFD:
    LD A,$32
    JR FB_FAIL
FB_BAD:
    LD A,$28
    JR FB_FAIL
FB_ERRT:
    LD A,$29
FB_FAIL:
    LD (ERRCODE),A
    PUSH AF
    LD A,$04                ; モータ OFF
    OUT ($DC),A
    POP AF
    SCF
    RET

; ------------------------------------------------------------
; FD: 論理セクタ (LD_LSEC) を FDSEC へ読む (ROM 側、CALL 可能)
; シリンダ = 論理トラック/2, H = 1-(論理トラック mod 2),
; 論理トラック = LSEC/16, セクタ番号 = (LSEC mod 16)+1
; ------------------------------------------------------------
FdReadLsec:
    LD HL,(LD_LSEC)
    LD A,L
    AND $0F
    INC A
    LD C,A                  ; C = セクタ番号 R
    ; HL = LSEC を 4 回右シフト → 論理トラック
    SRL H
    RR L
    SRL H
    RR L
    SRL H
    RR L
    SRL H
    RR L                    ; HL = 論理トラック
    LD A,L
    AND 1
    LD D,A                  ; D = 論理側面 (0/1)
    LD A,1
    SUB D
    LD D,A                  ; D = H (物理ヘッド)
    SRL L                   ; L = シリンダ (論理トラック < 128 前提)
    LD B,L                  ; B = シリンダ
    ; ---- FdReadSector 本体 (B=シリンダ, C=R, D=H) ----
    ; 側面選択: H=1 → $FF, H=0 → $FE (bit0 のみ意味がある)
    LD A,D
    OR A
    LD A,$FF
    JR NZ,FRS_SIDE
    LD A,$FE
FRS_SIDE:
    OUT ($DD),A
    ; シーク (必要な場合のみ)
    LD A,(FDCYL)
    CP B
    JR Z,FRS_NOSEEK
    LD A,B
    XOR $FF
    OUT ($DB),A             ; データレジスタ = 目標トラック (反転)
    LD A,$E7                ; ~$18 Seek
    OUT ($D8),A
    CALL FdWaitBusy
    RET C
    LD A,B
    LD (FDCYL),A
FRS_NOSEEK:
    LD A,B
    XOR $FF
    OUT ($D9),A             ; トラックレジスタ (反転)
    LD A,C
    XOR $FF
    OUT ($DA),A             ; セクタレジスタ (反転)
    LD A,$7F                ; ~$80 Read Sector (単一)
    OUT ($D8),A
    LD HL,FDSEC
    LD DE,256
    LD BC,60000             ; ウォッチドッグ
FRS_POLL:
    IN A,($D8)
    XOR $FF                 ; 論理ステータス
    BIT 1,A                 ; DRQ?
    JR Z,FRS_NDRQ
    IN A,($DB)              ; データ: FDC の読み戻し反転で論理値が得られる
    LD (HL),A               ; (ディスク側が反転記録のため二重反転しない)
    INC HL
    DEC DE
    LD A,D
    OR E
    JR NZ,FRS_POLL
    ; 全バイト受領 → Busy 解除待ち
    CALL FdWaitBusy
    RET C
    ; エラービット確認 (RNF/CRC)
    IN A,($D8)
    XOR $FF
    AND $18
    JR NZ,FRS_EBIT
    OR A
    RET
FRS_NDRQ:
    BIT 0,A                 ; Busy 継続中?
    JR NZ,FRS_WD
    ; Busy が落ちたのに DE 残り → 異常終了
    JR FRS_EBIT
FRS_WD:
    DEC BC
    LD A,B
    OR C
    JR NZ,FRS_POLL
    SCF                     ; タイムアウト
    RET
FRS_EBIT:
    SCF
    RET

; FD: Busy 解除待ち (タイムアウト付き)。CF=1 で失敗 (BC 保存)
FdWaitBusy:
    PUSH BC
    LD BC,60000
FWB_L:
    IN A,($D8)
    XOR $FF
    AND $01
    JR Z,FWB_OK
    DEC BC
    LD A,B
    OR C
    JR NZ,FWB_L
    POP BC
    SCF
    RET
FWB_OK:
    POP BC
    OR A
    RET

; ------------------------------------------------------------
; 終了スタブを $1040 へ再配置する
; ------------------------------------------------------------
TrampRestore:
    LD HL,TRAMP_SRC
    LD DE,STUB
    LD BC,TRAMP_LEN
    LDIR
    RET

; ------------------------------------------------------------
; 追加モニタコマンド M & 補助文字列
; ------------------------------------------------------------
PrintAddrColon:
    CALL NewLine
    CALL PrintHex16
    LD A,':'
    CALL PutCh
    LD A,' '
    JP PutCh

; ------------------------------------------------------------
; RAM トランポリン (STUB=$1040 へコピーして使う小さなコード群。
; バンク切替を跨ぐコピー/ジャンプは ROM から直接実行できないため)
;   TRAMP ($1040): OUT (E1) → LDIR → OUT (E3) → RET
;   JMPGO ($1047): OUT (E1) → JP (HL)
;   ZGO   ($104A): OUT (E1) → LDIR → JP $0000
; ------------------------------------------------------------
TRAMP_SRC:
    OUT ($E1),A
    LDIR
    OUT ($E3),A
    RET
JMPGO_SRC:
    OUT ($E1),A
    JP (HL)
ZGO_SRC:
    OUT ($E1),A
    LDIR
    JP $0000
POKE_HI_SRC:
    OUT ($E1),A
    LD (HL),B
    OUT ($E3),A
    RET
TRAMP_END:
TRAMP_LEN EQU TRAMP_END - TRAMP_SRC

; ============================================================
; QD 書込み下位ルーチン群 ($F9B1-$FA00 隙間 + $F2BB-$F318 等を使用)
; ============================================================
; Break パルス発行 (WR5=$FA → wait → WR5=$EA)
QdWriteByte:
    PUSH HL
    PUSH AF
    LD HL,30000
QWB_L:
    IN A,($F6)
    AND $04                 ; RR0 bit2: TX Empty
    JR NZ,QWB_GO
    DEC HL
    LD A,H
    OR L
    JR NZ,QWB_L
    POP AF
    POP HL
    LD A,$28
    SCF
    RET
QWB_GO:
    POP AF
    OUT ($F4),A
    POP HL
    OR A
    RET

QdBreakPulse:
    LD A,$05
    OUT ($F6),A
    LD A,$FA
    OUT ($F6),A
    LD BC,8
    CALL DELAY
    LD A,$05
    OUT ($F6),A
    LD A,$EA
    OUT ($F6),A
    RET

; WR5 RTS=High (読み取りモード/書込み停止)
QdWr5RtsHi:
    LD A,$05
    OUT ($F6),A
    LD A,$08
    OUT ($F6),A
    RET

; TX 完了待ち + Break パルス (DataBreak 生成 + WriteCrc 確定)
QdFlushBreak:
    PUSH HL
    LD HL,30000
QFB_L:
    LD A,$01
    OUT ($F6),A             ; Ch.A RR1 選択
    IN A,($F6)
    BIT 0,A                 ; All Sent?
    JR NZ,QFB_GO
    DEC HL
    LD A,H
    OR L
    JR NZ,QFB_L
QFB_GO:
    POP HL
    LD BC,18                ; 1バイトシフト完了 (>282T)
    CALL DELAY
    JR QdBreakPulse

; 書込みゲートON + 先頭/現在 Break から開始
QdWriteEnter:
    LD A,$05
    OUT ($F6),A
    LD A,$EA                ; WR5: TX有効, RTS=Low (wrga=0)
    OUT ($F6),A
    JR QdBreakPulse

; ブロック書込み: A=フラグ, HL=ペイロード先頭, BC=ペイロード長
; $D000 以上は FDSEC ($C000) へ 256B 以下で中継 (TRAMP) する
QdWriteBlock:
    PUSH HL
    LD E,A                  ; E = フラグ (QdWriteByte は DE 保存)
    LD A,$A5
    CALL QdWriteByte
    JR C,QWBK_POPERR
    LD A,E
    CALL QdWriteByte
    JR C,QWBK_POPERR
    LD A,C
    CALL QdWriteByte
    JR C,QWBK_POPERR
    LD A,B
    CALL QdWriteByte
    JR C,QWBK_POPERR
    POP HL
QWBK_LP:
    LD A,B
    OR C
    JP Z,QdFlushBreak
    LD A,H
    CP $D0
    JR NC,QWBK_HI
    LD A,(HL)
    CALL QdWriteByte
    RET C
    INC HL
    DEC BC
    JR QWBK_LP
QWBK_HI:
    ; n = min(BC, 256) を FDSEC 経由で送出
    LD A,B
    OR A
    JR Z,QWBK_H1
    PUSH BC                 ; 残り > 255 → 256B チャンク
    LD BC,256
    JR QWBK_H2
QWBK_H1:
    PUSH BC                 ; 残り = C (<256)
QWBK_H2:
    PUSH BC
    LD DE,FDSEC
    CALL TRAMP              ; HL 進み、DE=FDSEC+n
    POP BC
    PUSH HL                 ; 次ソースアドレス
    LD HL,FDSEC
QWBK_HS:
    LD A,(HL)
    CALL QdWriteByte
    JR C,QWBK_HPOP
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,QWBK_HS
    POP HL
    POP BC                  ; 元の残り
    LD A,B
    OR A
    JR Z,QWBK_Z             ; <256 だったので残り 0
    DEC B                   ; 残り -= 256
    JR QWBK_LP
QWBK_Z:
    LD BC,0
    JR QWBK_LP
QWBK_HPOP:
    POP HL
    POP BC
    RET
QWBK_POPERR:
    POP HL
    RET

; BSD ブロック書込み: A=フラグ(3/7), HL=データ先頭, BC=有効バイト数(0..$0400)
; ヘッダ長 = BC+2, 先頭2Bに有効バイト数(BC)を送出してから QWBK_LP を共有
QdWriteBsdBlock:
    PUSH HL
    LD E,A                  ; E = フラグ
    LD A,$A5
    CALL QdWriteByte
    JR C,QWBK_POPERR
    LD A,E
    CALL QdWriteByte
    JR C,QWBK_POPERR
    PUSH BC                 ; 有効バイト数を保存
    INC BC
    INC BC                  ; ペイロード長 = 有効長 + 2
    LD A,C
    CALL QdWriteByte
    JR C,QWBK_BPOP
    LD A,B
    CALL QdWriteByte
    JR C,QWBK_BPOP
    POP BC                  ; 有効バイト数
    LD A,C
    CALL QdWriteByte
    JR C,QWBK_POPERR
    LD A,B
    CALL QdWriteByte
    JR C,QWBK_POPERR
    POP HL
    JR QWBK_LP
QWBK_BPOP:
    POP BC
    JR QWBK_POPERR

; ---- cmd02: Format ----
QIO_FMT:
    LD A,1
    CALL QdChkRdy
    JP C,QIO_ERR
    CALL QdMotorOn
    CALL QdWriteEnter
    LD A,$A5
    CALL QdWriteByte
    JP C,QR_ERRM
    XOR A                   ; ブロック数 = 0
    CALL QdWriteByte
    JP C,QR_ERRM
    CALL QdFlushBreak
    CALL QdWr5RtsHi
    CALL QdMotorOff
    XOR A
    LD (HDPT),A
    JP QIO_OK

; ---- cmd04: Write (QDPB: 1=情報のみ, 2=データのみ, 4=情報+データ) ----
QIO_WR:
    LD A,1
    CALL QdChkRdy
    JP C,QIO_ERR
    LD A,(QDPB)
    CP 1
    JR Z,QWR_GO
    CP 2
    JR Z,QWR_GO
    CP 4
    JR Z,QWR_GO
    CP 6
    JR Z,QWR_GO
    LD A,$29
    JP QIO_ERR
QWR_GO:
    CALL TrampRestore
    CALL QdMotorOn
    CALL QdRdBlkFile
    JP C,QR_ERRM
    LD A,(QW_CNT)
    LD B,A
    CALL QdSkipN
    JP C,QR_ERRM
QWR_ATEND:
    LD BC,45                ; 末尾 sync ($16,$16) を SIO に吐き出させ DataBreak 上へ
    CALL DELAY
    CALL QdWriteEnter
    LD C,0                  ; 追加ブロック数
    LD A,(QDPB)
    CP 2
    JP Z,QWR_DONLY
    ; 情報ブロック書込み (64B from QDPC)
    LD HL,(QDPC)
    LD A,(HL)
    CP 3
    LD A,0
    JR NZ,QWR_IFL
    LD A,2
QWR_IFL:
    PUSH BC
    LD BC,64
    CALL QdWriteBlock
    POP BC
    JP C,QR_ERRM
    INC C
    LD A,(QDPB)
    CP 1
    JP Z,QWR_UPD
    ; QDPB=4/6: 続けてデータブロック (QDPG, QDPI)。属性3 (または bit1) は BSD 出力
    LD A,(QDPB)
    BIT 1,A
    JR NZ,QWR_BSD
    LD HL,(QDPC)
    LD A,(HL)
    CP $03
    JR Z,QWR_BSD
    LD HL,(QDPG)
    PUSH BC
    LD BC,(QDPI)
    LD A,5
    CALL QdWriteBlock
    POP BC
    JP C,QR_ERRM
    INC C
    JR QWR_UPD
QWR_BSD:
    LD A,C
    LD (QB_PEND),A
    LD HL,(QDPG)
    LD (LD_DEST),HL
    LD HL,(QDPI)
    LD (LD_LEFT),HL
QWR_BLP:
    LD HL,(LD_LEFT)
    LD A,H
    CP 4
    JR C,QWR_BLAST
    JR NZ,QWR_BFULL
    LD A,L
    OR A
    JR Z,QWR_BLAST
QWR_BFULL:
    LD BC,$0400
    LD A,3
    JR QWR_BDO
QWR_BLAST:
    LD B,H
    LD C,L
    LD A,7
QWR_BDO:
    LD (CHUNK),BC
    LD HL,(LD_DEST)
    CALL QdWriteBsdBlock
    JP C,QR_ERRM
    LD HL,QB_PEND
    INC (HL)
    LD BC,(CHUNK)
    LD HL,(LD_DEST)
    ADD HL,BC
    LD (LD_DEST),HL
    LD HL,(LD_LEFT)
    OR A
    SBC HL,BC
    LD (LD_LEFT),HL
    LD A,H
    OR L
    JR NZ,QWR_BLP
    LD A,(QB_PEND)
    LD C,A
    JR QWR_UPD
QWR_DONLY:
    ; QDPB=2: データブロック (QDPC, QDPE)
    LD HL,(QDPC)
    PUSH BC
    LD BC,(QDPE)
    LD A,5
    CALL QdWriteBlock
    POP BC
    JP C,QR_ERRM
    INC C
QWR_UPD:
    LD A,(QW_CNT)
    ADD A,C
    LD (QW_CNT),A
    CALL QdWr5RtsHi
    CALL QdMotorOff
    ; 先頭へ戻し Block File (Buffer[0..9]) のブロック数を更新
    CALL QdMotorOn
    CALL QdWriteEnter
    LD A,$A5
    CALL QdWriteByte
    JP C,QR_ERRM
    LD A,(QW_CNT)
    CALL QdWriteByte
    JP C,QR_ERRM
    CALL QdFlushBreak
    CALL QdWr5RtsHi
    CALL QdMotorOff
    JP QIO_OK

QdSioInit:
    LD A,$18
    OUT ($F6),A             ; Ch.A チャネルリセット
    LD A,$18
    OUT ($F7),A             ; Ch.B チャネルリセット
    LD A,$04                ; Ch.A WR4 選択
    OUT ($F6),A
    LD A,$10                ; WR4: BISYNC, x1 クロック
    OUT ($F6),A
    LD A,$06                ; Ch.A WR6 選択
    OUT ($F6),A
    LD A,$16                ; WR6: シンク文字 1 = $16
    OUT ($F6),A
    LD A,$07                ; Ch.A WR7 選択
    OUT ($F6),A
    LD A,$16                ; WR7: シンク文字 2 = $16
    OUT ($F6),A
    LD A,$05                ; Ch.A WR5 選択
    OUT ($F6),A
    LD A,$08                ; WR5: TX 有効, RTS=High (読み取りモード)
    OUT ($F6),A
    LD A,$03                ; Ch.A WR3 選択
    OUT ($F6),A
    LD A,$C0                ; WR3: 8bit 受信, 受信無効 (ハントは読む直前)
    OUT ($F6),A
    LD A,$05                ; Ch.B WR5 選択
    OUT ($F7),A
    XOR A                   ; WR5: DTR=High (モータ OFF)
    OUT ($F7),A
    RET

CmosOutBlk:                 ; $F9F4-$F9FC 空きギャップへ配置 (9B)
    LD A,(HL)
    OUT ($FA),A
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,CmosOutBlk
    RET

; キー表 [列*8+行] → ASCII (KeyboardMatrix の配置に基づく)
KEYTBL:
    DB 13,0,0,0,0,0,0,0                 ; 列0: CR
    DB 0,0,0,0,0,0,'Z','Y'              ; 列1
    DB 'X','W','V','U','T','S','R','Q'  ; 列2
    DB 'P','O','N','M','L','K','J','I'  ; 列3
    DB 'H','G','F','E','D','C','B','A'  ; 列4
    DB '8','7','6','5','4','3','2','1'  ; 列5
    DB '.',',','9','0',' ','-',0,0      ; 列6
    DB '/',0,0,0,0,0,0,0                ; 列7
    DB 0,0,0,0,0,0,0,8                 ; 列8: BS (行7)

    ; ============================================================
; QDIO ($FA00) — QDTBL ($1130) 経由の QD 入出力 (KB 02 §5.3)
;   戻り値: 成功 CF=0 / 失敗 CF=1, A=エラーコード
;   実装: 01 Ready確認, 02 Format, 03 Read, 04 Write, 05 HDPTクリア, 06 モータOFF
; ============================================================
    DS ($FA00 - $), $FF
    ASSERT $ == $FA00

QDIO:
    PUSH BC
    PUSH DE
    PUSH HL
    LD A,I                  ; P/V = 呼出し元の IFF2
    DI                      ; QD シリアル転送中は割り込みを禁止 (純正 $FA05 契約)
    PUSH AF                 ; (SP) 下位バイトに P/V を退避
    LD A,(QDPA)
    CP 1
    JR Z,QIO_RDY
    CP 2
    JP Z,QIO_FMT
    CP 3
    JR Z,QIO_READ
    CP 4
    JP Z,QIO_WR
    CP 5
    JR Z,QIO_HDCLR
    CP 6
    JR Z,QIO_MOFF
    LD A,$29
    JR QIO_ERR
QIO_HDCLR:
    XOR A
    LD (HDPT),A
    JR QIO_OK
QIO_MOFF:
    CALL QdMotorOff
QIO_OK:
    XOR A                   ; A=0, CF=0
    JR QIO_RET
QIO_ERR:
    SCF
QIO_RET:
    POP HL                  ; L = 退避済み F (A と CF は保持される)
    BIT 2,L                 ; bit2 = P/V (元の IFF2; CF/A は不変)
    JR Z,QIO_NOEI
    EI
QIO_NOEI:
    POP HL
    POP DE
    POP BC
    RET

; ---- cmd01: Ready 確認 (QDPB=0: Ready のみ / ≠0: 書込み保護も) ----
QIO_RDY:
    LD A,(QDPB)
    CALL QdChkRdy
    JR C,QIO_ERR
    JR QIO_OK
QIO_NRDY:
    LD A,$32                ; Not ready
    JR QIO_ERR

; 挿入/書込チェック (A != 0 で書込保護も検査) → CF=1 で A=$32/$2E
QdChkRdy:
    PUSH AF
    CALL QdSioInit
    IN A,($F6)
    BIT 3,A
    JR NZ,QCR_INS
    POP AF
    LD A,$32
    SCF
    RET
QCR_INS:
    POP AF
    OR A
    RET Z
    IN A,($F6)
    BIT 5,A
    JR NZ,QCR_OK
    LD A,$2E
    SCF
    RET
QCR_OK:
    OR A
    RET

; ---- cmd03: Read ----
QIO_READ:
    LD A,(QDPB)
    OR A
    JP NZ,QR_DATA
    ; -- 情報ブロック読み: HDPT 以降で最初の情報ブロック → (QDPC)、HDPT := idx+1 --
    CALL QdStartRead
    JR C,QR_ERRM
    LD A,(HDPT)
    LD (QR_TGT),A
    LD HL,QW_CNT
    CP (HL)
    JP NC,QR_NFND
    XOR A
    LD (QR_IDX),A
QR_I_L:
    LD A,(QR_IDX)
    LD HL,QR_TGT
    CP (HL)
    JR C,QR_I_SKP           ; idx < HDPT → 完全読み捨て
    LD HL,QDSCR             ; 候補ブロックをスクラッチ ($C100) へ
    LD (QDST),HL
    LD HL,65                ; 64B を高速パスで読める上限
    LD (QMAX),HL
    CALL QdRdBlock
    JR C,QR_ERRM
    CP 0                    ; 情報ブロックのフラグは 0 か 2
    JR Z,QR_I_HIT
    CP 2
    JR NZ,QR_I_NXT          ; データブロック等はスキップして次の情報ブロックへ
QR_I_HIT:
    LD HL,QDSCR
    LD DE,(QDPC)
    LD BC,64
    LDIR
    LD A,(QR_IDX)
    INC A
    LD (HDPT),A
    JR QR_I_DONE
QR_I_SKP:
    CALL QdSkipBlk
    JR C,QR_ERRM
QR_I_NXT:
    LD HL,QR_IDX
    INC (HL)
    JR QR_I_L
QR_I_DONE:
    CALL QdMotorOff
    JP QIO_OK
QdSkipBlk:
    LD HL,0
    LD (QMAX),HL
    JP QdRdBlock
QdSkipN:                    ; B ブロック読み捨て (B=0 は何もしない)
    LD A,B
    OR A
    RET Z
QSN_L:
    PUSH BC
    CALL QdSkipBlk
    POP BC
    RET C
    DJNZ QSN_L
    RET
QR_NFND:
    LD A,$28
    JR QR_ERRM2
QR_ERRM:
    ; A = 下位ルーチンのエラーコード
QR_ERRM2:
    PUSH AF
    CALL QdMotorOff
    POP AF
    JP QIO_ERR
    ; -- データ読み: HDPT のブロックからデータを (QDPC) へ、HDPT を進める --
QR_DATA:
    CALL QdStartRead
    JR C,QR_ERRM
    ; HDPT == 0 なら idx 0、1 以降なら (HDPT-1) の情報ブロックを読んで直後のデータへ
    LD A,(HDPT)
    OR A
    JR Z,QR_D_0
    DEC A
QR_D_0:
    LD (QR_TGT),A
    LD B,A
    CALL QdSkipN
    JR C,QR_ERRM
QR_D_TGT:
    LD HL,IBUFE
    LD (QDST),HL
    LD HL,65
    LD (QMAX),HL
    CALL QdRdBlock
    JR C,QR_ERRM
    CP 0
    JR Z,QR_D_BODY
    CP 2
    JP NZ,QR_NFND
QR_D_BODY:
    LD A,(QR_TGT)
    INC A
    LD (HDPT),A             ; HDPT := 情報ブロックの直後
    LD A,(IBUFE)            ; 属性
    CP $03
    JR Z,QRD_BSD
    ; OBJ 等: 単一データブロック
    LD HL,(QDPC)
    LD (QDST),HL
    LD HL,(QDPE)
    LD A,H
    OR L
    JR NZ,QRD_LIM
    LD HL,$FFFF
QRD_LIM:
    LD (QMAX),HL
    CALL QdRdBlock
    JR C,QR_ERRM
    JP QR_D_DONE
QRD_BSD:
    ; BSD: ブロック列 (フラグ 3/7)。ペイロード先頭 2B = 有効バイト数
    LD HL,(QDPC)
    LD (QDST),HL            ; 現在の格納先
QRD_B_L:
    CALL QdRdBlkHdr
    JP C,QR_ERRM
    CALL QdReadByte         ; 有効バイト数 低位
    JR C,QR_TO2
    LD E,A
    CALL QdCrcByte
    CALL QdReadByte         ; 有効バイト数 高位
    JR C,QR_TO2
    LD D,A
    CALL QdCrcByte          ; DE = 有効バイト数
    LD (TMPW),DE            ; 有効バイト数を退避
    LD HL,(QW_SIZE)
    DEC HL
    DEC HL
    LD B,H
    LD C,L                  ; BC = データ部の長さ
    LD HL,(QDST)
    LD (CRCPTR),HL          ; 後計算の開始位置
QRD_B_D:
    LD A,B
    OR C
    JR Z,QRD_B_CRC
    CALL QdReadByte
    JR C,QR_TO2
    LD (HL),A
    INC HL
    DEC BC
    JR QRD_B_D
QRD_B_CRC:
    CALL QdReadCrcPair
    JP C,QR_ERRM2
    LD HL,(CRCPTR)          ; データ範囲の CRC を後計算
    LD BC,(QW_SIZE)
    DEC BC
    DEC BC
    CALL QdCrcRangeS
    CALL QdCrcCheck
    JP C,QRD_B_BAD          ; 不一致: A=$29
    ; 格納先を有効バイト数だけ進め、HDPT を1進める
    LD HL,(QDST)
    LD DE,(TMPW)
    ADD HL,DE
    LD (QDST),HL
    LD HL,HDPT
    INC (HL)
    LD A,(QW_FLAG)
    CP 7                    ; 最終ブロック
    JR Z,QRD_B_END
    CP 3
    JP NZ,QR_NFND
    JP QRD_B_L
QRD_B_BAD:
    LD A,$29
    JP QR_ERRM2
QR_D_DONE:
    LD HL,HDPT
    INC (HL)
QRD_B_END:
    CALL QdMotorOff
    JP QIO_OK
QR_TO2:
    LD A,$28
    JP QR_ERRM2

; ============================================================
; QD 低レベルルーチン (SIO Ch.A = データ, Ch.B = ドライブ制御)
; ============================================================
; モータ ON + 必ず先頭へリストアさせる。
; ドライブの仕様: モータ継続中に DTR を落とすだけだと現在位置から
; 再開 (resume) してしまう。RTS-A を Low (書込みゲート側) にした
; 状態で DTR を落とすとリストア経路に入り、先頭から送り始める。
QdMotorOn:
    LD A,$05
    OUT ($F6),A
    LD A,$0A                ; Ch.A WR5: TX有効 + RTS=Low (書込みゲート)
    OUT ($F6),A
    LD A,$05
    OUT ($F7),A
    LD A,$82                ; Ch.B WR5: DTR=Low (モータ ON), RTS=Low
    OUT ($F7),A
    PUSH BC
    LD BC,7000              ; リストア完了待ち (約50ms)
    CALL DELAY
    POP BC
    LD A,$05
    OUT ($F6),A
    LD A,$08                ; Ch.A WR5: RTS=High (読み取りモード) へ戻す
    OUT ($F6),A
    RET

; モータ OFF (Ch.B DTR を High へ)
QdMotorOff:
    PUSH AF
    LD A,$05
    OUT ($F7),A
    XOR A
    OUT ($F7),A
    POP AF
    RET

; 1バイト受信 → A。タイムアウトで CF=1
QdReadByte:
    PUSH HL
    LD HL,30000
QRB_L:
    IN A,($F6)              ; Ch.A RR0
    AND $01                 ; bit0: 受信データあり
    JR NZ,QRB_RD
    DEC HL
    LD A,H
    OR L
    JR NZ,QRB_L
    POP HL
    SCF
    RET
QRB_RD:
    IN A,($F4)              ; Ch.A データ
    POP HL
    OR A                    ; CF=0
    RET

; CRC-16/ARC 更新: A のバイトを (QCRC) へ反映。AF/BC/DE/HL を保存
; テーブル駆動 (ビット毎ループでは QD のバイト周期 282T に間に合わず
; FIFO オーバーランでデータが落ちるため)
QdCrcByte:
    PUSH AF
    PUSH BC
    PUSH DE
    PUSH HL
    LD HL,(QCRC)            ; L=低位, H=高位
    XOR L                   ; A = (crc低位 ^ バイト) = テーブル添字
    LD E,A
    LD D,0
    EX DE,HL                ; DE = crc, HL = 添字
    ADD HL,HL
    LD BC,CRCTBL
    ADD HL,BC               ; HL = テーブル要素のアドレス
    LD A,(HL)               ; テーブル低位
    INC HL
    LD C,(HL)               ; C = テーブル高位
    XOR D                   ; 新crc低位 = テーブル低位 ^ crc高位
    LD L,A
    LD H,C                  ; 新crc高位 = テーブル高位
    LD (QCRC),HL
    POP HL
    POP DE
    POP BC
    POP AF
    RET

; CRC-16/ARC テーブル (ビルド時に Lua で生成。手書き転記ではない)
CRCTBL:
    LUA ALLPASS
        local poly = 0xA001
        for i = 0, 255 do
            local crc = i
            for b = 1, 8 do
                if (crc & 1) ~= 0 then
                    crc = (crc >> 1) ~ poly
                else
                    crc = crc >> 1
                end
            end
            sj.add_word(crc)
        end
    ENDLUA

; ハント開始: FIFO を空にし、エラーリセット後 WR3 でハント投入
QdHunt:
    LD B,64
QH_D:
    IN A,($F6)
    AND $01
    JR Z,QH_GO
    IN A,($F4)
    DJNZ QH_D
QH_GO:
    LD A,$30                ; WR0 エラーリセット
    OUT ($F6),A
    LD A,$03                ; WR3 選択
    OUT ($F6),A
    LD A,$F3                ; 8bit受信+受信有効+ハント開始+シンク除去
    OUT ($F6),A
    RET

; データマーク ($A5) 待ち: CRC を 0 初期化して $A5 を取り込む
QdWaitMark:
    LD HL,0
    LD (QCRC),HL
    LD B,16                 ; 先行バイトの読み飛ばし上限
QWM_L:
    CALL QdReadByte
    JR C,QWM_E
    CP $A5
    JR Z,QWM_OK
    DJNZ QWM_L
QWM_E:
    LD A,$28
    SCF
    RET
QWM_OK:
    CALL QdCrcByte
    OR A
    RET

; CRC 2バイト読み (低位先 → LD_CRC)
QdReadCrcPair:
    CALL QdReadByte
    JR C,QRCP_TO
    LD (LD_CRC),A
    CALL QdReadByte
    JR C,QRCP_TO
    LD (LD_CRC+1),A
    OR A
    RET
QRCP_TO:
    LD A,$28
    SCF
    RET

; CRC 2バイト読み + 照合
QdRdCrc2:
    CALL QdReadCrcPair
    RET C
    JP QdCrcCheck

; CRC 照合: 計算値 (QCRC) と受信値 (LD_CRC) を比較する。
; 受信値が $FFFF の場合は「CRC プレースホルダ」(エミュレータが
; .mzt から合成したイメージ等、CRC が記録されていないメディア)
; として無条件に OK とする (純正モニタもこの種のメディアを
; 起動できるため、互換性維持として合わせる)。
; OK: CF=0 / NG: CF=1, A=$29
QdCrcCheck:
    LD HL,(LD_CRC)          ; L=低位, H=高位
    LD A,L
    AND H
    INC A
    JR Z,QCC_OK             ; 両バイト $FF → プレースホルダ
    LD HL,(QCRC)
    LD A,(LD_CRC)
    CP L
    JR NZ,QCC_BAD
    LD A,(LD_CRC+1)
    CP H
    JR NZ,QCC_BAD
QCC_OK:
    OR A
    RET
QCC_BAD:
    LD A,$29                ; CRC エラー
    SCF
    RET

; ブロックファイル (先頭ブロック) を読む → A = ファイル数
QdRdBlkFile:
    CALL QdHunt
    CALL QdWaitMark
    RET C
    CALL QdReadByte         ; ファイル数
    JR C,QBF_TO
    LD (QW_CNT),A
    CALL QdCrcByte
    CALL QdRdCrc2
    RET C
    LD A,(QW_CNT)
    OR A
    RET
QBF_TO:
    LD A,$28
    SCF
    RET

; ブロックヘッダ読み: フラグ + サイズ。CRC はサイズまで取り込み済み
; 戻り: A = フラグ, BC = ペイロードサイズ
QdRdBlkHdr:
    CALL QdHunt
    CALL QdWaitMark
    RET C
    CALL QdReadByte         ; フラグ
    JR C,QBH_TO
    LD (QW_FLAG),A
    CALL QdCrcByte
    CALL QdReadByte         ; サイズ低位
    JR C,QBH_TO
    LD C,A
    CALL QdCrcByte
    CALL QdReadByte         ; サイズ高位
    JR C,QBH_TO
    LD B,A
    CALL QdCrcByte
    LD (QW_SIZE),BC
    LD A,(QW_FLAG)
    OR A
    RET
QBH_TO:
    LD A,$28
    SCF
    RET

; 通常ブロック読み: ヘッダ + ペイロード (QDST/QMAX で格納制御) + CRC
; 戻り: A = フラグ, BC = ペイロードサイズ
; レジスタ内で CRC-16/ARC を並列更新し 282T/byte 以内に収めて FIFO オーバーランを防止する。
QdRdBlock:
    CALL QdRdBlkHdr
    RET C                   ; BC = QW_SIZE
    LD HL,(QCRC)
    EX DE,HL                ; DE = 現在の QCRC
    LD BC,CRCTBL
    EXX                     ; BC' = CRCTBL, DE' = QCRC
    LD HL,(QDST)            ; HL = 格納先ポインタ
    LD DE,(QMAX)            ; DE = 残り格納上限
    LD BC,(QW_SIZE)         ; BC = 総ペイロードバイト数
QRD_L:
    LD A,B
    OR C
    JR Z,QRD_END
    IN A,($F6)              ; RR0
    RRA                     ; bit0 -> CF
    JR C,QRD_RX
    PUSH HL
    LD HL,30000
QRD_W:
    IN A,($F6)
    RRA
    JR C,QRD_RX2
    DEC HL
    LD A,H
    OR L
    JR NZ,QRD_W
    POP HL
    JR QRD_TO
QRD_RX2:
    POP HL
QRD_RX:
    IN A,($F4)              ; データ受信
    EX AF,AF'               ; A' = 受信バイト
    LD A,D
    OR E
    JR Z,QRD_SKP
    EX AF,AF'
    LD (HL),A
    INC HL
    DEC DE
    JR QRD_CRCB
QRD_SKP:
    EX AF,AF'
QRD_CRCB:
    EXX
    XOR E                   ; A = byte ^ crc_lo
    LD L,A
    LD H,0
    ADD HL,HL
    ADD HL,BC               ; HL = CRCTBL + idx*2
    LD A,(HL)
    INC HL
    XOR D                   ; table_lo ^ crc_hi
    LD E,A
    LD D,(HL)               ; new crc_hi
    EXX
    DEC BC
    JR QRD_L
QRD_END:
    EXX
    EX DE,HL
    LD (QCRC),HL
QRD_CRC:
    CALL QdRdCrc2
    RET C
    LD BC,(QW_SIZE)
    LD A,(QW_FLAG)
    OR A
    RET
QRD_TO:
    LD A,$28
    SCF
    RET

; CRC 後計算: HL=アドレス, BC=長さ の範囲を (QCRC) へ取り込む
; (受信完了後に時間的余裕がある場面専用。HL/BC は消費される)
QdCrcRangeS:
    LD A,B
    OR C
    RET Z
    LD A,(HL)
    CALL QdCrcByte          ; レジスタは保存される
    INC HL
    DEC BC
    JR QdCrcRangeS

; ------------------------------------------------------------
; CMOS RAM (MZ-1R12) ブート本体 + * EB / * ES コマンド
; ------------------------------------------------------------
CmosBootBody:
    CALL TrampRestore
    CALL CmosProbe
    JR Z,CBB_NOM
    LD HL,0
    CALL CmosSeek
    LD HL,QDSCR
    LD B,32
CBB_RH:
    IN A,($F9)
    LD (HL),A
    INC HL
    DJNZ CBB_RH
    LD HL,QDSCR
    LD DE,CMOS_SIG
    LD B,6
CBB_SG:
    LD A,(DE)
    CP (HL)
    JR NZ,CBB_NOM
    INC HL
    INC DE
    DJNZ CBB_SG
    LD HL,(QDSCR+6)
    PUSH HL
    CALL CheckCmosSz
    POP HL
    JR C,CBB_NOM
    LD (LD_SIZE),HL
    LD HL,(QDSCR+8)
    LD (TMPW),HL
    LD HL,(QDSCR+10)
    LD (LD_EXEC),HL
    LD HL,$1200
    LD BC,(LD_SIZE)
    LD DE,0
CBB_RD:
    IN A,($F9)
    LD (HL),A
    ADD A,E
    LD E,A
    JR NC,CBB_SNC
    INC D
CBB_SNC:
    INC HL
    DEC BC
    LD A,B
    OR C
    JR NZ,CBB_RD
    LD HL,(QDSCR+28)
    OR A
    SBC HL,DE
    JR NZ,CBB_BADSUM
    XOR A
    LD (QDSCR+28),A
    LD HL,QDSCR+12
    CALL PrintLoadingName
    JP CB_POST
CBB_BADSUM:
    LD A,$29
    JR CBB_FAIL
CBB_NOM:
    LD A,$32
CBB_FAIL:
    LD (ERRCODE),A
    SCF
    RET

; $EF1D (QbFromIbufeWrap) 用: TrampRestore + IPL 現在カーソル位置へファイル名のみ出力し改行
PrintNameIpl:
    CALL TrampRestore
    LD HL,IBUFE+1
    LD B,17
PNI_L:
    LD A,(HL)
    CP $0D
    JR Z,PNI_CR
    OR A
    JR Z,PNI_CR
    CALL $0012
    INC HL
    DJNZ PNI_L
PNI_CR:
    JP $0006

; ---- 6KB ちょうどにパディング ----
    DS ($10000 - $), $FF
    END
