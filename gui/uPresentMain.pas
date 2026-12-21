unit uPresentMain;
{$mode objfpc}{$H+}
{ The main window of mkpresent: menu, tool strip, a tab for each deck, the slide sorter at the left and the slide in the
  middle. The look is mkwrite's. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, Dialogs, ExtCtrls, StdCtrls, LCLType, Math, Contnrs, FileUtil,
  BGRABitmap, BGRABitmapTypes, uTheme, uFlat, uTabs, uSlide, uSlideEdit, uSlideCanvas, uSorter, uSlideDraw, StrUtils, uOdp, uPptxIn,
  uSlidePdf, uSlideMd, uImage, uRich, uStyleDlg, uHelper, uHelperDlg, uSlideHelper, uSplitDlg, uMasterEdit, uThemeDlg, uDeckTheme, uColorDlg, uMasterDlg, uFooterDlg, uAboutDlg, uVersion, uPptxOut, uTransDlg, uTableDlg, uMedia, uShow, uLinkDlg, uMediaDlg, uCropDlg, uImageConv, uAnimDlg, uAnim, uLineDlg, uShapeDlg;

const
  NoCharStyle = '(no character style)';
  HelperCmdBase = 1000;        { menu commands of helper actions: base + helper * 100 + action }

type
  TCmd = (cmTransition, cmSecAdd, cmSecRename, cmSecRemove, cmShowStart, cmShowCurrent, cmRehearse, cmAnimPreview, cmShowPresenter, cmAbout, cmHeaderFooter, cmMasterText, cmMasterDark, cmMasterUse, cmMasterNew, cmMasterRename, cmMasterDelete, cmFieldNumber, cmFieldDate, cmPhDate, cmShapeFill, cmShapeLine, cmLineStyle, cmTheme, cmMasterEnter, cmMasterApply, cmMasterCancel, cmLayoutNew, cmLayoutRename, cmLayoutDelete, cmMasterBg,
    cmPhTitle, cmPhSubtitle, cmPhBody, cmPhFooter, cmPhNumber, cmHelperEdit, cmHelperManage, cmNew, cmOpen, cmSave, cmSaveAs, cmExportPdf, cmExportPptx, cmImportMd, cmExportMd, cmCloseTab, cmQuit,
    cmUndo, cmRedo, cmDelete, cmEditText,
    cmNewSlide, cmDupSlide, cmSlideCut, cmSlideCopy, cmSlidePaste, cmDelSlide, cmHide, cmSlideUp, cmSlideDown,
    cmTextBox, cmRect, cmEllipse, cmRoundRect, cmTriangle, cmDiamond, cmBlockArrow, cmStar, cmCross, cmMoreShapes, cmLine, cmArrow, cmPicture, cmMedia, cmTable,
    cmRowAbove, cmRowBelow, cmColLeft, cmColRight, cmDelRow, cmDelCol, cmMergeRight, cmMergeDown, cmSplitCell,
    cmFront, cmBack, cmForward, cmBackward, cmFlipH, cmFlipV, cmRotR, cmRotL, cmRotReset, cmMediaTimes, cmCrop, cmAnim, cmGroup, cmUngroup, cmResetPlace,
    cmBold, cmItalic, cmUnderline, cmLink, cmStyles, cmDark, cmAutofit, cmCut, cmCopy, cmPaste, cmSelectAll, cmAlignL, cmAlignC, cmAlignR, cmAlignT, cmAlignM, cmAlignB, cmDistH, cmDistV, cmTextColor, cmLeft, cmCenter, cmRight,
    cmLayoutBase = 300);    { the layouts of a master follow: 300 + number; the enumeration above must stay below it (helper commands start at 1000) }

  TDeckTab = class
  public
    Deck: TDeck;
    Ed: TDeckEditor;
    FileName: string;
    Modified: Boolean;
    RealDeck: TDeck;               { while the master is being edited, Deck and Ed are the scratch ones }
    RealEd: TDeckEditor;
    Session: TMasterSession;
    constructor Create;
    destructor Destroy; override;
    function Caption: string;
  end;

  TMainForm = class(TForm)
  private
    FMenu: TFlatMenuBar;
    FBar, FBar2: TPanel;
    FStyleBox, FCharBox, FFontBox, FSizeBox: TFlatCombo;
    FBtnB, FBtnI, FBtnU: TFlatTool;
    FPalette: TFlatPalette;
    FNotes: TMemo;
    FNotesSplit: TSplitter;
    FNotesPushed: Boolean;
    FPresenterView: Boolean;
    FHelpers: array of THelperInfo;
    FHelperKeys, FHelperCmds: TStringList;
    FSplitOpt: TSplitOptions;
    FNotice: string;
    FLayoutFor: string;
    FTabBar: TFlatTabs;
    FStatus: TFlatStatus;
    FSorter: TSlideSorter;
    FCtxList: TFlatList;
    FCtxItems: TStringList;
    FCanvas: TSlideCanvas;
    FSplit: TSplitter;
    FLayoutBox: TFlatCombo;
    FTabs: TList;
    FCur: Integer;
    FSyncing: Boolean;
    procedure LoadHelpers;
    function HelpersPath: string;
    procedure AddHelperMenu;
    procedure RunHelperAction(HelperIdx, ActionIdx: Integer; Edit: Boolean);
    procedure EditHelperText;
    procedure ManageHelpers;
    function HelperKeyCheck(const Combo, Who: string): string;
    procedure HelperWait;
    procedure BuildMenus;
    function CurMaster: TMaster;
    procedure MasterAdmin(Cmd: TCmd);
    procedure EnterMaster;
    procedure LeaveMaster(Apply: Boolean);
    procedure MasterCommand(Cmd: TCmd);
    procedure SyncMasterView;
    procedure BuildToolbar;
    procedure Run(Cmd: TCmd);
    procedure MenuCommand(Cmd: Integer);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ButtonClick(Sender: TObject);
    function Tab: TDeckTab;
    procedure NewTab(ADeck: TDeck; const AFile: string; Reuse: Boolean = False);
    procedure SelectTab(Index: Integer);
    procedure TabSelected(Sender: TObject; Index: Integer);
    procedure TabClosed(Sender: TObject; Index: Integer);
    procedure TabMoved(Sender: TObject; From, To_: Integer);
    procedure CloseTab(Index: Integer);
    function ConfirmDiscard(T: TDeckTab): Boolean;
    function SaveTab(T: TDeckTab; AsNew: Boolean): Boolean;
    procedure OpenFile(const FileName: string);
    procedure OpenUser(const FileName: string);
    procedure UpdateAll;
    procedure UpdateTitle;
    procedure UpdateStatus;
    procedure CanvasChanged(Sender: TObject);
    procedure CanvasSelection(Sender: TObject);
    procedure SorterSelect(Sender: TObject);
    procedure SorterMoved(Sender: TObject);
    procedure SorterSection(Sender: TObject);
    procedure SorterContext(Sender: TObject);
    procedure SorterPick(Sender: TObject);
    procedure SectionCommand(Cmd: TCmd);
    procedure LayoutPicked(Sender: TObject);
    procedure EdChanged(Sender: TObject);
    procedure DoClose(Sender: TObject; var CanClose: Boolean);
    procedure InsertPicture;
    procedure FillLayoutBox;
    function AddButton(const Cap, Tip: string; Cmd: TCmd; x: Integer; Style: TFontStyles; Bar: TPanel = nil): TFlatTool;
    function FormatCombo(x, w: Integer; Edit: Boolean; Sel: TNotifyEvent): TFlatCombo;
    procedure StyleSelect(Sender: TObject);
    procedure CharStyleSelect(Sender: TObject);
    procedure FontSelect(Sender: TObject);
    procedure SizeSelect(Sender: TObject);
    procedure ColorPicked(Sender: TObject);
    procedure FormatState(Sender: TObject);
    procedure FillStyleBox;
    procedure NotesChange(Sender: TObject);
    procedure NotesEnter(Sender: TObject);
    procedure LoadNotes;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure OpenForDemo;
  end;

implementation

constructor TDeckTab.Create;
begin
  Deck := TDeck.Create;
  Ed := TDeckEditor.Create(Deck);
end;

destructor TDeckTab.Destroy;
begin
  if Session <> nil then
  begin
    Session.Free;
    Session := nil;
    Ed.Free;
    Deck := RealDeck;
    Ed := RealEd;
  end;
  Ed.Free;
  Deck.Free;
  inherited Destroy;
end;

function TDeckTab.Caption: string;
begin
  if FileName = '' then Result := 'Untitled' else Result := ExtractFileName(FileName);
end;

{ ===================================================================== window }

constructor TMainForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  InitScale;
  ApplyThemeColors(GetSetting('dark', '0') = '1');
  Caption := 'mkpresent';
  Width := S_(1200);
  Height := S_(800);
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;
  Color := Theme.Bg;
  FTabs := TList.Create;
  FCur := -1;
  FMenu := TFlatMenuBar.Create(Self);
  FMenu.Parent := Self;
  FMenu.Align := alTop;
  FMenu.Height := S_(34);
  FMenu.OnCommand := @MenuCommand;
  BuildToolbar;
  FBar.Top := FMenu.Height;
  FBar2.Top := FBar.Top + FBar.Height;
  FStatus := TFlatStatus.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := S_(26);
  FTabBar := TFlatTabs.Create(Self);
  FTabBar.Parent := Self;
  FTabBar.Align := alTop;
  FTabBar.Height := S_(34);
  FTabBar.Top := FBar2.Top + FBar2.Height;
  FTabBar.OnSelect := @TabSelected;
  FTabBar.OnClose := @TabClosed;
  FTabBar.OnMoved := @TabMoved;
  FSorter := TSlideSorter.Create(Self);
  FSorter.Parent := Self;
  FSorter.Align := alLeft;
  FSorter.Width := S_(190);
  FSorter.OnSelect := @SorterSelect;
  FSorter.OnMoved := @SorterMoved;
  FSorter.OnSection := @SorterSection;
  FSorter.OnContext := @SorterContext;
  FCtxList := TFlatList.Create(Self);
  FCtxList.OnPick := @SorterPick;
  FCtxItems := TStringList.Create;
  FSplit := TSplitter.Create(Self);
  FSplit.Parent := Self;
  FSplit.Align := alLeft;
  FSplit.Left := FSorter.Width + 1;
  FSplit.Width := S_(4);
  FSplit.MinSize := S_(120);
  FCanvas := TSlideCanvas.Create(Self);
  FCanvas.Parent := Self;
  FCanvas.Align := alClient;
  FCanvas.OnChanged := @CanvasChanged;
  FCanvas.OnSelection := @CanvasSelection;
  FCanvas.OnFormatState := @FormatState;
  FNotes := TMemo.Create(Self);
  FNotes.Parent := Self;
  FNotes.Align := alBottom;
  FNotes.Height := S_(80);
  FStatus.Top := 10000;       { bottom controls stack by Top: status lowest, then the notes, then their splitter }
  FNotes.Top := 9000;
  FNotes.BorderStyle := bsNone;
  FNotes.Color := Theme.Panel;
  FNotes.Font.Name := Theme.SansName;
  FNotes.Font.Height := -S_(15);
  FNotes.Font.Color := Theme.Text;
  FNotes.ScrollBars := ssAutoVertical;
  FNotes.OnChange := @NotesChange;
  FNotes.OnEnter := @NotesEnter;
  FNotesSplit := TSplitter.Create(Self);
  FNotesSplit.Parent := Self;
  FNotesSplit.Align := alBottom;
  FNotesSplit.Top := 8000;
  FNotesSplit.Height := S_(4);
  FNotesSplit.MinSize := S_(40);
  FSplitOpt := DefaultSplitOptions;
  LoadHelpers;
  FPresenterView := Screen.MonitorCount > 1;
  BuildMenus;
  OnCloseQuery := @DoClose;
  NewTab(TDeck.Create, '');
  if ParamCount >= 1 then OpenUser(ParamStr(1));
  ActiveControl := FCanvas;
end;

destructor TMainForm.Destroy;
var
  i: Integer;
begin
  for i := 0 to FTabs.Count - 1 do TDeckTab(FTabs[i]).Free;
  FTabs.Free;
  inherited Destroy;
end;

function TMainForm.AddButton(const Cap, Tip: string; Cmd: TCmd; x: Integer; Style: TFontStyles; Bar: TPanel): TFlatTool;
begin
  Result := TFlatTool.Create(Self);
  if Bar = nil then Bar := FBar;
  Result.Parent := Bar;
  Result.SetBounds(x, S_(5), S_(32), S_(32));
  Result.Text := Cap;
  Result.Hint := Tip;
  Result.ShowHint := True;
  Result.FontStyle := Style;
  Result.Tag := Ord(Cmd);
  Result.OnClick := @ButtonClick;
end;

procedure TMainForm.BuildToolbar;
var
  x: Integer;
begin
  FBar := TPanel.Create(Self);
  FBar.Parent := Self;
  FBar.Align := alTop;
  FBar.Height := S_(42);
  FBar.BevelOuter := bvNone;
  FBar.Color := Theme.Bg;
  x := S_(10);
  AddButton('+', 'New slide (Ctrl+M)', cmNewSlide, x, []);              Inc(x, S_(40));
  FLayoutBox := TFlatCombo.Create(Self);
  FLayoutBox.Parent := FBar;
  FLayoutBox.SetBounds(x, S_(5), S_(170), S_(32));
  FLayoutBox.OnSelect := @LayoutPicked;                                 Inc(x, S_(184));
  AddButton('T', 'Text box', cmTextBox, x, []);                         Inc(x, S_(34));
  AddButton(#$25AD, 'Rectangle', cmRect, x, []);                        Inc(x, S_(34));
  AddButton(#$25EF, 'Ellipse', cmEllipse, x, []);                       Inc(x, S_(34));
  AddButton(#$25A3, 'Picture', cmPicture, x, []);                       Inc(x, S_(46));
  { the second row: the text }
  FBar2 := TPanel.Create(Self);
  FBar2.Parent := Self;
  FBar2.Align := alTop;
  FBar2.Height := S_(42);
  FBar2.BevelOuter := bvNone;
  FBar2.Color := Theme.Bg;
  x := S_(10);
  FStyleBox := FormatCombo(x, S_(150), False, @StyleSelect);             Inc(x, S_(156));
  FCharBox := FormatCombo(x, S_(170), False, @CharStyleSelect);          Inc(x, S_(176));
  FFontBox := FormatCombo(x, S_(200), True, @FontSelect);
  FFontBox.Items.Assign(Screen.Fonts);                                   Inc(x, S_(206));
  FSizeBox := FormatCombo(x, S_(80), True, @SizeSelect);
  FSizeBox.Items.CommaText := '12,14,16,18,20,24,28,32,36,40,44,48,54,60,72,88';
                                                                         Inc(x, S_(92));
  FBtnB := AddButton('B', 'Bold (Ctrl+B)', cmBold, x, [fsBold], FBar2);              Inc(x, S_(34));
  FBtnI := AddButton('I', 'Italic (Ctrl+I)', cmItalic, x, [fsItalic], FBar2);        Inc(x, S_(34));
  FBtnU := AddButton('U', 'Underline (Ctrl+U)', cmUnderline, x, [fsUnderline], FBar2); Inc(x, S_(34));
  AddButton('A', 'Text color', cmTextColor, x, [], FBar2).Bar := -2;                Inc(x, S_(44));
  AddButton('', 'Align left', cmLeft, x, [], FBar2).Glyph := tgLeft;                Inc(x, S_(34));
  AddButton('', 'Center', cmCenter, x, [], FBar2).Glyph := tgCenter;                Inc(x, S_(34));
  AddButton('', 'Align right', cmRight, x, [], FBar2).Glyph := tgRight;
  FPalette := TFlatPalette.Create(Self);
  FPalette.Parent := Self;
  FPalette.Visible := False;
  FPalette.OnPick := @ColorPicked;
end;

function TMainForm.FormatCombo(x, w: Integer; Edit: Boolean; Sel: TNotifyEvent): TFlatCombo;
begin
  Result := TFlatCombo.Create(Self);
  Result.Parent := FBar2;
  Result.SetBounds(x, S_(5), w, S_(32));
  Result.Editable := Edit;
  Result.OnSelect := Sel;
end;

procedure TMainForm.BuildMenus;

  procedure Item(const Cap: string; Cmd: TCmd; Key: Word = 0; Shift: TShiftState = []);
  begin
    FMenu.AddItem(Cap, Ord(Cmd), Key, Shift);
  end;

begin
  FMenu.AddMenu('File', 'F');
  Item('New', cmNew, VK_N, [ssCtrl]);
  Item('Open...', cmOpen, VK_O, [ssCtrl]);
  Item('Save', cmSave, VK_S, [ssCtrl]);
  Item('Save As...', cmSaveAs, VK_S, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Export PDF...', cmExportPdf);
  Item('Export PowerPoint...', cmExportPptx);
  Item('Import Outline (Markdown)...', cmImportMd);
  Item('Export Outline (Markdown)...', cmExportMd);
  FMenu.AddSep;
  Item('Close Tab', cmCloseTab, VK_W, [ssCtrl]);
  Item('Quit', cmQuit, VK_Q, [ssCtrl]);
  FMenu.AddMenu('Edit', 'E');
  Item('Undo', cmUndo, VK_Z, [ssCtrl]);
  Item('Redo', cmRedo, VK_Y, [ssCtrl]);
  FMenu.AddSep;
  Item('Cut', cmCut, VK_X, [ssCtrl]);
  Item('Copy', cmCopy, VK_C, [ssCtrl]);
  Item('Paste', cmPaste, VK_V, [ssCtrl]);
  FMenu.AddSep;
  Item('Select All Objects', cmSelectAll, VK_A, [ssCtrl, ssShift]);
  Item('Edit Text', cmEditText, VK_F2);
  Item('Delete Object', cmDelete, VK_DELETE, [ssCtrl]);
  FMenu.AddMenu('Slide', 'S');
  Item('New Slide', cmNewSlide, VK_M, [ssCtrl]);
  Item('Duplicate Slide', cmDupSlide, VK_D, [ssCtrl, ssShift]);
  Item('Delete Slide', cmDelSlide);
  Item('Cut Slide', cmSlideCut);
  Item('Copy Slide', cmSlideCopy);
  Item('Paste Slide', cmSlidePaste);
  Item('Hide / Show Slide', cmHide);
  Item('Transition...', cmTransition);
  FMenu.AddSep;
  Item('Add Section Here...', cmSecAdd);
  Item('Rename Section...', cmSecRename);
  Item('Remove Section', cmSecRemove);
  FMenu.AddSep;
  Item('Move Slide Up', cmSlideUp, VK_PRIOR, [ssCtrl, ssShift]);
  Item('Move Slide Down', cmSlideDown, VK_NEXT, [ssCtrl, ssShift]);
  FMenu.AddMenu('Master', 'M');
  Item('Edit Master and Layouts', cmMasterEnter);
  Item('Master of This Slide...', cmMasterUse);
  Item('New Master (Copy of This One)...', cmMasterNew);
  Item('Rename Master...', cmMasterRename);
  Item('Delete Master', cmMasterDelete);
  Item('Apply and Close Master View', cmMasterApply);
  Item('Discard Master Changes', cmMasterCancel);
  FMenu.AddSep;
  Item('New Layout (Copy of This One)', cmLayoutNew);
  Item('Rename Layout...', cmLayoutRename);
  Item('Delete Layout', cmLayoutDelete);
  Item('Background Colour...', cmMasterBg);
  Item('Text Colour...', cmMasterText);
  FMenu.AddCheck('Dark Master (Light Text on Dark)', Ord(cmMasterDark));
  FMenu.AddSep;
  Item('Add Title Placeholder', cmPhTitle);
  Item('Add Subtitle Placeholder', cmPhSubtitle);
  Item('Add Body Placeholder', cmPhBody);
  Item('Add Footer Placeholder', cmPhFooter);
  Item('Add Slide Number Placeholder', cmPhNumber);
  Item('Add Date Placeholder', cmPhDate);
  FMenu.AddMenu('Format', 'o');
  Item('Styles...', cmStyles, VK_F11);
  Item('Theme...', cmTheme);
  Item('Link...', cmLink, VK_K, [ssCtrl]);
  Item('Shape Fill...', cmShapeFill);
  Item('Shape Outline...', cmShapeLine);
  Item('Outline Style...', cmLineStyle);
  FMenu.AddCheck('Shrink Text on Overflow', Ord(cmAutofit));
  FMenu.AddMenu('Table', 'T');
  Item('Row Above', cmRowAbove);
  Item('Row Below', cmRowBelow);
  Item('Column Left', cmColLeft);
  Item('Column Right', cmColRight);
  FMenu.AddSep;
  Item('Delete Row', cmDelRow);
  Item('Delete Column', cmDelCol);
  FMenu.AddSep;
  Item('Merge with Cell Right', cmMergeRight);
  Item('Merge with Cell Below', cmMergeDown);
  Item('Split Cell', cmSplitCell);
  FMenu.AddMenu('Insert', 'I');
  Item('Text Box', cmTextBox);
  Item('Rectangle', cmRect);
  Item('Ellipse', cmEllipse);
  Item('Rounded Rectangle', cmRoundRect);
  Item('Triangle', cmTriangle);
  Item('Diamond', cmDiamond);
  Item('Block Arrow', cmBlockArrow);
  Item('Star', cmStar);
  Item('Cross', cmCross);
  Item('More Shapes...', cmMoreShapes);
  Item('Line', cmLine);
  Item('Arrow', cmArrow);
  Item('Video or Sound...', cmMedia);
  Item('Table...', cmTable);
  Item('Picture...', cmPicture);
  FMenu.AddSep;
  Item('Header and Footer...', cmHeaderFooter);
  Item('Slide Number', cmFieldNumber);
  Item('Date', cmFieldDate);
  FMenu.AddMenu('Arrange', 'A');
  Item('Bring to Front', cmFront);
  Item('Send to Back', cmBack);
  Item('Bring Forward', cmForward);
  Item('Send Backward', cmBackward);
  FMenu.AddSep;
  Item('Group', cmGroup, VK_G, [ssCtrl]);
  Item('Ungroup', cmUngroup, VK_G, [ssCtrl, ssShift]);
  FMenu.AddSep;
  Item('Rotate Right 90°', cmRotR);
  Item('Rotate Left 90°', cmRotL);
  Item('Reset Rotation', cmRotReset);
  Item('Flip Line Horizontally', cmFlipH);
  Item('Flip Line Vertically', cmFlipV);
  FMenu.AddSep;
  Item('Video and Sound Times...', cmMediaTimes);
  Item('Crop Picture...', cmCrop);
  Item('Animation...', cmAnim);
  Item('Preview Animation', cmAnimPreview);
  FMenu.AddSep;
  Item('Align Left', cmAlignL);
  Item('Align Center', cmAlignC);
  Item('Align Right', cmAlignR);
  Item('Align Top', cmAlignT);
  Item('Align Middle', cmAlignM);
  Item('Align Bottom', cmAlignB);
  Item('Distribute Horizontally', cmDistH);
  Item('Distribute Vertically', cmDistV);
  FMenu.AddSep;
  Item('Reset to Layout Position', cmResetPlace);
  AddHelperMenu;
  FMenu.AddMenu('View', 'V');
  Item('Dark Theme', cmDark);
  FMenu.AddMenu('Slide Show', 'W');
  Item('From Beginning', cmShowStart, VK_F5);
  Item('From Current Slide', cmShowCurrent, VK_F5, [ssShift]);
  Item('Preview Animation of This Slide', cmAnimPreview);
  Item('Rehearse Timings', cmRehearse);
  FMenu.AddCheck('Presenter View', Ord(cmShowPresenter));
  FMenu.AddMenu('Help', 'H');
  Item('About mkpresent', cmAbout);
end;

{ the master of the slide being edited }
function TMainForm.CurMaster: TMaster;
begin
  Result := nil;
  if (Tab = nil) or (Tab.Deck.MasterCount = 0) then Exit;
  if Tab.Ed.CurrentSlide <> nil then Result := Tab.Deck.FindMaster(Tab.Ed.CurrentSlide.Master);
  if Result = nil then Result := Tab.Deck.Masters[0];
end;

procedure TMainForm.MasterAdmin(Cmd: TCmd);
var
  t: TDeckTab;
  nm, cur, chosen: string;
  names: TStringList;
  i: Integer;
  all: Boolean;
begin
  t := Tab;
  if t = nil then Exit;
  if t.Session <> nil then begin FNotice := 'Close the master view first (Master > Apply and Close Master View)'; Exit; end;
  FCanvas.EndEdit;
  CloseFlatPopups;
  cur := CurMaster.Name;
  case Cmd of
    cmMasterUse:
      begin
        names := TStringList.Create;
        try
          for i := 0 to t.Deck.MasterCount - 1 do names.Add(t.Deck.Masters[i].Name);
          if MasterChoiceDialog(Self, names, cur, chosen, all) then
          begin
            t.Ed.ChangeMaster(chosen, all);
            t.Modified := True;
          end;
        finally
          names.Free;
        end;
      end;
    cmMasterNew:
      begin
        nm := cur + ' 2';
        if InputQuery('New Master', 'Name of the new master', nm) then
        begin
          t.Ed.NewMaster(cur, nm);
          if t.Deck.FindMaster(Trim(nm)) <> nil then FNotice := 'Master ' + Trim(nm) + ' made: Master > Master of This Slide... uses it'
          else FNotice := 'There is a master of that name already';
          t.Modified := True;
        end;
      end;
    cmMasterRename:
      begin
        nm := cur;
        if InputQuery('Rename Master', 'Name of the master', nm) and (Trim(nm) <> cur) then
        begin
          t.Ed.RenameMaster(cur, nm);
          t.Modified := True;
        end;
      end;
    cmMasterDelete:
      if t.Deck.MasterCount < 2 then FNotice := 'A deck needs a master'
      else if MessageDlg('mkpresent', 'Delete the master ' + cur + '? Its slides move to another master.', mtConfirmation, [mbYes, mbNo], 0) = mrYes then
      begin
        t.Ed.DeleteMaster(cur);
        t.Modified := True;
      end;
  end;
  FillLayoutBox;
  UpdateAll;
end;

procedure TMainForm.FillLayoutBox;
var
  m: TMaster;
  i: Integer;
begin
  FLayoutBox.Items.Clear;
  FLayoutFor := '';
  if (Tab = nil) or (Tab.Deck.MasterCount = 0) then Exit;
  m := CurMaster;
  FLayoutFor := m.Name;
  for i := 0 to High(m.Layouts) do FLayoutBox.Items.Add(m.Layouts[i].Name);
end;

procedure TMainForm.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  cmd: Integer;
begin
  if (Key = VK_ESCAPE) and FlatPopupOpen then begin CloseFlatPopups; Key := 0; Exit; end;
  if FMenu.HandleKey(Key, Shift) then begin Key := 0; Exit; end;
  { while typing in a frame, only commands with Ctrl (save, new ...) are the menu's }
  if FCanvas.Editing and not (ssCtrl in Shift) then Exit;
  if FCanvas.Editing and (ssCtrl in Shift) and (Key in [VK_Z, VK_Y, VK_B, VK_I, VK_U, VK_A, VK_C, VK_X, VK_V]) then Exit;
  { typing in the notes or in the font box: the keys are for that field }
  if (ActiveControl is TCustomEdit) and (not (ssCtrl in Shift) or (Key in [VK_C, VK_X, VK_V, VK_Z, VK_Y, VK_A])) then Exit;
  if FMenu.FindShortcut(Key, Shift, cmd) then
  begin
    Key := 0;
    MenuCommand(cmd);
  end;
end;

procedure TMainForm.ButtonClick(Sender: TObject);
begin
  Run(TCmd((Sender as TControl).Tag));
end;

procedure TMainForm.MenuCommand(Cmd: Integer);
begin
  if Cmd >= HelperCmdBase then
  begin
    RunHelperAction((Cmd - HelperCmdBase) div 100, (Cmd - HelperCmdBase) mod 100, False);
    FCanvas.SetFocus;
    Exit;
  end;
  Run(TCmd(Cmd));
end;

{ ===================================================================== tabs }

function TMainForm.Tab: TDeckTab;
begin
  if (FCur >= 0) and (FCur < FTabs.Count) then Result := TDeckTab(FTabs[FCur]) else Result := nil;
end;

procedure TMainForm.EdChanged(Sender: TObject);
begin
  if Tab <> nil then Tab.Modified := True;
  SyncMasterView;
end;

procedure TMainForm.NewTab(ADeck: TDeck; const AFile: string; Reuse: Boolean);
var
  t: TDeckTab;
begin
  t := TDeckTab.Create;
  t.Ed.Free;
  t.Deck.Free;
  t.Deck := ADeck;
  t.Ed := TDeckEditor.Create(ADeck);
  t.FileName := AFile;
  { a new deck that is still untouched is replaced by the one opened }
  if Reuse and (FTabs.Count = 1) and (TDeckTab(FTabs[0]).FileName = '') and not TDeckTab(FTabs[0]).Modified and
     (TDeckTab(FTabs[0]).Deck.SlideCount <= 1) then
  begin
    FCanvas.EndEdit;
    TDeckTab(FTabs[0]).Free;
    FTabs.Clear;
    FTabBar.Delete(0);
    FCur := -1;
  end;
  if ADeck.SlideCount = 0 then t.Ed.AddSlide('Title Slide');
  t.Ed.ClearUndo;
  FTabs.Add(t);
  FTabBar.Add(t.Caption, False);
  SelectTab(FTabs.Count - 1);
end;

procedure TMainForm.SelectTab(Index: Integer);
begin
  if (Index < 0) or (Index >= FTabs.Count) then Exit;
  FCanvas.EndEdit;
  FCur := Index;
  FSyncing := True;
  FTabBar.Index := Index;
  FSyncing := False;
  FCanvas.SetEditor(Tab.Ed);
  FSorter.SetEditor(Tab.Ed);
  FillLayoutBox;
  UpdateAll;
end;

procedure TMainForm.TabSelected(Sender: TObject; Index: Integer);
begin
  if not FSyncing then SelectTab(Index);
end;

procedure TMainForm.TabClosed(Sender: TObject; Index: Integer);
begin
  CloseTab(Index);
end;

procedure TMainForm.TabMoved(Sender: TObject; From, To_: Integer);
begin
  FTabs.Move(From, To_);
  FCur := FTabBar.Index;
end;

function TMainForm.ConfirmDiscard(T: TDeckTab): Boolean;
begin
  Result := True;
  if not T.Modified then Exit;
  case MessageDlg('mkpresent', 'Save changes to ' + T.Caption + ' first?', mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
    mrYes: Result := SaveTab(T, False);
    mrNo: Result := True;
  else
    Result := False;
  end;
end;

procedure TMainForm.CloseTab(Index: Integer);
var
  t: TDeckTab;
begin
  t := TDeckTab(FTabs[Index]);
  if Index = FCur then LeaveMaster(True);
  if not ConfirmDiscard(t) then Exit;
  FCanvas.EndEdit;
  if FTabs.Count = 1 then
  begin
    { the last one is replaced by an empty deck }
    NewTab(TDeck.Create, '');
    FTabs.Delete(0);
    FTabBar.Delete(0);
    t.Free;
    SelectTab(0);
    Exit;
  end;
  FTabs.Delete(Index);
  FTabBar.Delete(Index);
  t.Free;
  if FCur >= FTabs.Count then FCur := FTabs.Count - 1;
  SelectTab(Min(FCur, FTabs.Count - 1));
end;

procedure TMainForm.DoClose(Sender: TObject; var CanClose: Boolean);
var
  i: Integer;
begin
  CanClose := True;
  for i := 0 to FTabs.Count - 1 do
  begin
    SelectTab(i);
    if not ConfirmDiscard(TDeckTab(FTabs[i])) then begin CanClose := False; Exit; end;
  end;
end;

{ ===================================================================== files }

function TMainForm.SaveTab(T: TDeckTab; AsNew: Boolean): Boolean;
var
  d: TSaveDialog;
  fn: string;
  w: TStringList;
begin
  Result := False;
  if T.Session <> nil then LeaveMaster(True);
  fn := T.FileName;
  if AsNew or (fn = '') then
  begin
    d := TSaveDialog.Create(Self);
    try
      d.Filter := 'OpenDocument Presentation (*.odp)|*.odp';
      d.DefaultExt := 'odp';
      d.Options := d.Options + [ofOverwritePrompt];
      if fn <> '' then d.FileName := fn;
      if not d.Execute then Exit;
      fn := d.FileName;
    finally
      d.Free;
    end;
  end;
  w := TStringList.Create;
  try
    try
      SaveOdp(T.Deck, fn, w);
    except
      on E: Exception do begin MessageDlg('Save', E.Message, mtError, [mbOK], 0); Exit; end;
    end;
  finally
    w.Free;
  end;
  T.FileName := fn;
  T.Modified := False;
  FTabBar.SetTab(FTabs.IndexOf(T), T.Caption, False);
  UpdateTitle;
  Result := True;
end;

procedure TMainForm.OpenFile(const FileName: string);
var
  d: TDeck;
  w: TStringList;
begin
  d := TDeck.Create;
  w := TStringList.Create;
  try
    try
      if LowerCase(ExtractFileExt(FileName)) = '.pptx' then LoadPptx(d, FileName, w)
      else LoadOdp(d, FileName, w);
    except
      on E: Exception do
      begin
        d.Free;
        MessageDlg('Open', E.Message, mtError, [mbOK], 0);
        Exit;
      end;
    end;
    if (LowerCase(ExtractFileExt(FileName)) = '.pptx') and (w.Count > 0) then
      MessageDlg('Import from PowerPoint', 'Not everything could be brought over:' + LineEnding + LineEnding + w.Text, mtInformation, [mbOK], 0);
  finally
    w.Free;
  end;
  if LowerCase(ExtractFileExt(FileName)) = '.pptx' then NewTab(d, '') else NewTab(d, FileName, True);
end;

procedure TMainForm.OpenUser(const FileName: string);
var
  nd: TDeck;
  w: TStringList;
begin
  if (LowerCase(ExtractFileExt(FileName)) = '.odp') or (LowerCase(ExtractFileExt(FileName)) = '.pptx') then OpenFile(FileName)
  else
  begin
    { a Markdown outline becomes a new deck }
    nd := TDeck.Create;
    w := TStringList.Create;
    try
      ImportOutlineFile(nd, FileName, DefaultOutlineOptions, w);
      NewTab(nd, '', True);
      Tab.Modified := True;
      UpdateAll;
      nd := nil;
    finally
      w.Free;
      nd.Free;
    end;
  end;
end;

procedure TMainForm.InsertPicture;
var
  d: TOpenDialog;
  data: RawByteString;
  mime: string;
  w, h: Integer;
  fs: TFileStream;
begin
  d := TOpenDialog.Create(Self);
  try
    d.Filter := 'Pictures|*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.tif;*.tiff;*.svg;*.emf;*.wmf|All files|*';
    if not d.Execute then Exit;
    fs := TFileStream.Create(d.FileName, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(data, fs.Size);
      if fs.Size > 0 then fs.ReadBuffer(data[1], fs.Size);
    finally
      fs.Free;
    end;
    if not (NormalizeImage(data, mime) and ImageInfo(data, mime, w, h)) then
    begin
      MessageDlg('Insert Picture', 'That picture cannot be read (PNG, JPEG, GIF, BMP and TIFF are; SVG, EMF and WMF need rsvg-convert, Inkscape or ImageMagick).', mtError, [mbOK], 0);
      Exit;
    end;
    Tab.Ed.AddPicture(data, w, h, ExtractFileName(d.FileName));
    Tab.Modified := True;
    UpdateAll;
  finally
    d.Free;
  end;
end;

{ ===================================================================== commands }

procedure TMainForm.Run(Cmd: TCmd);
var
  t: TDeckTab;
  ed: TDeckEditor;
  nt: TDeckTheme;
  cc, cc2: TColorChoice;
  fc: TFooterChoice;
  tc: TTransChoice;
  rl: TStringList;
  d: TOpenDialog;
  sd: TSaveDialog;
  nd: TDeck;
  w: TStringList;
  i, j, k: Integer;
  mime, cur, url, ltext: string;
  ms0, ms1: Integer;
  cr: array[0..3] of Integer;
  pickedKind: TObjKind;
  lwpt: Double;
  ldash: TLineDash;
  ans: TAnimSet;
  apos, ptrig: TAnimPos;
  cand: TStringList;
  cobj: TList;
  ci: Integer;
  ac: TAnimClass;
  media: RawByteString;
  fs: TFileStream;
  m: TMaster;
  sheet: TStyleDefArray;
  renames: TStyleRenames;
begin
  t := Tab;
  if t = nil then Exit;
  FNotice := '';
  if (t.Session <> nil) and (Cmd in [cmExportPdf, cmExportPptx, cmExportMd, cmSave, cmSaveAs, cmCloseTab]) then
  begin
    LeaveMaster(True);
    ed := t.Ed;
  end;
  ed := t.Ed;
  { text editing has its own undo: the frame under the caret first }
  if Ord(Cmd) >= Ord(cmLayoutBase) then
  begin
    m := CurMaster;
    k := Ord(Cmd) - Ord(cmLayoutBase);
    if k <= High(m.Layouts) then begin FCanvas.EndEdit; ed.AddSlide(m.Layouts[k].Name); t.Modified := True; UpdateAll; end;
    Exit;
  end;
  case Cmd of
    cmNew: NewTab(TDeck.Create, '');
    cmOpen:
      begin
        d := TOpenDialog.Create(Self);
        try
          d.Filter := 'Presentations (*.odp;*.pptx)|*.odp;*.pptx|All files|*';
          if d.Execute then OpenFile(d.FileName);
        finally
          d.Free;
        end;
      end;
    cmSave: SaveTab(t, False);
    cmSaveAs: SaveTab(t, True);
    cmExportPdf:
      begin
        sd := TSaveDialog.Create(Self);
        try
          sd.Filter := 'PDF (*.pdf)|*.pdf';
          sd.DefaultExt := 'pdf';
          if t.FileName <> '' then sd.FileName := ChangeFileExt(t.FileName, '.pdf');
          if sd.Execute then
            try
              ExportDeckPdf(t.Deck, sd.FileName);
            except
              on E: Exception do MessageDlg('Export PDF', E.Message, mtError, [mbOK], 0);
            end;
        finally
          sd.Free;
        end;
      end;
    cmExportPptx:
      begin
        sd := TSaveDialog.Create(Self);
        rl := TStringList.Create;
        try
          sd.Filter := 'PowerPoint (*.pptx)|*.pptx';
          sd.DefaultExt := 'pptx';
          if t.FileName <> '' then sd.FileName := ChangeFileExt(t.FileName, '.pptx');
          if sd.Execute then
            try
              SavePptx(t.Deck, sd.FileName, rl);
              if rl.Count > 0 then
                MessageDlg('Export PowerPoint', 'The file was written. Not everything could be exported:'#10 + rl.Text, mtInformation, [mbOK], 0)
              else FNotice := 'Exported ' + ExtractFileName(sd.FileName);
            except
              on E: Exception do MessageDlg('Export PowerPoint', E.Message, mtError, [mbOK], 0);
            end;
        finally
          rl.Free;
          sd.Free;
        end;
      end;
    cmImportMd:
      begin
        d := TOpenDialog.Create(Self);
        try
          d.Filter := 'Markdown (*.md;*.markdown;*.txt)|*.md;*.markdown;*.txt|All files|*';
          if d.Execute then
          begin
            nd := TDeck.Create;
            w := TStringList.Create;
            try
              try
                ImportOutlineFile(nd, d.FileName, DefaultOutlineOptions, w);
                NewTab(nd, '', True);
                Tab.Modified := True;
                nd := nil;
              except
                on E: Exception do MessageDlg('Import Outline', E.Message, mtError, [mbOK], 0);
              end;
            finally
              w.Free;
              nd.Free;
            end;
          end;
        finally
          d.Free;
        end;
      end;
    cmExportMd:
      begin
        sd := TSaveDialog.Create(Self);
        try
          sd.Filter := 'Markdown (*.md)|*.md';
          sd.DefaultExt := 'md';
          if t.FileName <> '' then sd.FileName := ChangeFileExt(t.FileName, '.md');
          if sd.Execute then
            try
              ExportOutlineFile(t.Deck, sd.FileName);
            except
              on E: Exception do MessageDlg('Export Outline', E.Message, mtError, [mbOK], 0);
            end;
        finally
          sd.Free;
        end;
      end;
    cmCloseTab: CloseTab(FCur);
    cmQuit: Close;
    cmUndo:
      begin
        FCanvas.EndEdit;
        ed.Undo;
        t.Modified := True;
        UpdateAll;
      end;
    cmRedo:
      begin
        FCanvas.EndEdit;
        ed.Redo;
        t.Modified := True;
        UpdateAll;
      end;
    cmDelete: begin FCanvas.EndEdit; ed.DeleteSelected; t.Modified := True; UpdateAll; end;
    cmEditText: FCanvas.BeginEdit(False);
    cmNewSlide:
      begin
        FCanvas.EndEdit;
        if (ed.CurrentSlide <> nil) and (ed.CurrentSlide.Layout = 'Title Slide') then ed.AddSlide('Title and Body')
        else if ed.CurrentSlide <> nil then ed.AddSlide(ed.CurrentSlide.Layout)
        else ed.AddSlide('Title Slide');
        t.Modified := True;
        UpdateAll;
        FCanvas.SetFocus;
      end;
    cmDupSlide: begin FCanvas.EndEdit; ed.DuplicateSlide; t.Modified := True; UpdateAll; end;
    cmSlideCut:
      begin
        FCanvas.EndEdit;
        ed.CutSlide;
        t.Modified := True;
        UpdateAll;
      end;
    cmSlideCopy: begin FCanvas.EndEdit; ed.CopySlide; end;
    cmSlidePaste:
      if not ed.HasSlideClip then FNotice := 'No slide has been cut or copied'
      else begin FCanvas.EndEdit; ed.PasteSlide; t.Modified := True; UpdateAll; end;
    cmDelSlide:
      begin
        FCanvas.EndEdit;
        if t.Deck.SlideCount > 1 then begin ed.DeleteSlide; t.Modified := True; UpdateAll; end;
      end;
    cmHide: begin ed.ToggleHidden; t.Modified := True; UpdateAll; end;
    cmSlideUp: begin ed.MoveSlideTo(ed.SlideIndex - 1); t.Modified := True; UpdateAll; end;
    cmSlideDown: begin ed.MoveSlideTo(ed.SlideIndex + 1); t.Modified := True; UpdateAll; end;
    cmTextBox:
      begin
        FCanvas.EndEdit;
        ed.AddTextBox(Rect100(t.Deck.Width div 4, t.Deck.Height div 3, t.Deck.Width div 2, 2200));
        t.Modified := True;
        UpdateAll;
        FCanvas.BeginEdit(False);
      end;
    cmRect, cmEllipse, cmRoundRect, cmTriangle, cmDiamond, cmBlockArrow, cmStar, cmCross, cmMoreShapes, cmLine, cmArrow:
      begin
        FCanvas.EndEdit;
        if Cmd = cmMoreShapes then
        begin
          CloseFlatPopups;
          if not ShapeChoiceDialog(Self, pickedKind) then Exit;
        end;
        case Cmd of
          cmMoreShapes: i := Ord(pickedKind);
          cmRect: i := Ord(okRect);
          cmEllipse: i := Ord(okEllipse);
          cmRoundRect: i := Ord(okRoundRect);
          cmTriangle: i := Ord(okTriangle);
          cmDiamond: i := Ord(okDiamond);
          cmBlockArrow: i := Ord(okRightArrow);
          cmStar: i := Ord(okStar);
          cmCross: i := Ord(okCross);
          cmLine: i := Ord(okLine);
        else i := Ord(okArrow);
        end;
        with ed.AddShape(TObjKind(i), Rect100(t.Deck.Width div 3, t.Deck.Height div 3, t.Deck.Width div 3, IfThen(Cmd in [cmLine, cmArrow], 0, t.Deck.Height div 3))) do
        begin
          HasFill := not (TObjKind(i) in [okLine, okArrow]);
          FillColor := t.Deck.Theme.Colors[3];
          FillSlot := 3;
          HasLine := True;
          LineColor := t.Deck.Theme.Colors[0];
          LineSlot := 0;
          LineWidth := 50;
        end;
        t.Modified := True;
        UpdateAll;
      end;
    cmPicture: begin FCanvas.EndEdit; InsertPicture; end;
    cmMedia:
      begin
        FCanvas.EndEdit;
        d := TOpenDialog.Create(Self);
        try
          d.Filter := MediaFilter;
          if d.Execute then
          begin
            mime := MediaMimeOfFile(d.FileName);
            if mime = '' then MessageDlg('Insert Video or Sound', 'That kind of file is not one mkpresent takes (mp4, mov, webm, ogv, avi, mp3, m4a, wav, ogg).', mtError, [mbOK], 0)
            else
            begin
              fs := TFileStream.Create(d.FileName, fmOpenRead or fmShareDenyWrite);
              try
                SetLength(media, fs.Size);
                if fs.Size > 0 then fs.ReadBuffer(media[1], fs.Size);
              finally
                fs.Free;
              end;
              ed.AddMedia(media, mime, ExtractFileName(d.FileName));
              t.Modified := True;
              UpdateAll;
            end;
          end;
        finally
          d.Free;
        end;
      end;
    cmTable:
      begin
        FCanvas.EndEdit;
        i := 3;
        j := 3;
        if TableDialog(Self, i, j) then
        begin
          ed.AddTable(i, j);
          t.Modified := True;
          UpdateAll;
          FCanvas.BeginEdit(False);
        end;
      end;
    cmRowAbove..cmDelCol, cmMergeRight..cmSplitCell:
      begin
        if FCanvas.CellRC(i, j) then
        begin
          FCanvas.EndEdit;
          case Cmd of
            cmRowAbove: ed.TableOp(toRowAbove, i, j);
            cmRowBelow: ed.TableOp(toRowBelow, i, j);
            cmColLeft: ed.TableOp(toColLeft, i, j);
            cmColRight: ed.TableOp(toColRight, i, j);
            cmDelRow: ed.TableOp(toDelRow, i, j);
            cmDelCol: ed.TableOp(toDelCol, i, j);
            cmMergeRight: ed.TableOp(toMergeRight, i, j);
            cmMergeDown: ed.TableOp(toMergeDown, i, j);
            cmSplitCell: ed.TableOp(toSplit, i, j);
          end;
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmFront: begin ed.BringToFront; t.Modified := True; UpdateAll; end;
    cmBack: begin ed.SendToBack; t.Modified := True; UpdateAll; end;
    cmForward: begin ed.Forward; t.Modified := True; UpdateAll; end;
    cmBackward: begin ed.Backward; t.Modified := True; UpdateAll; end;
    cmGroup: begin FCanvas.EndEdit; ed.GroupSelected; t.Modified := True; UpdateAll; end;
    cmUngroup: begin FCanvas.EndEdit; ed.UngroupSelected; t.Modified := True; UpdateAll; end;
    cmRotR: begin ed.RotateSelected(90, True); t.Modified := True; UpdateAll; end;
    cmRotL: begin ed.RotateSelected(-90, True); t.Modified := True; UpdateAll; end;
    cmMediaTimes:
      if ed.SelectedMedia <> nil then
      begin
        ms0 := ed.SelectedMedia.MediaStart;
        ms1 := ed.SelectedMedia.MediaEnd;
        if MediaTimesDialog(Self, ms0, ms1) then begin ed.SetMediaTimes(ms0, ms1); t.Modified := True; UpdateAll; end;
      end
      else ShowMessage('Select a video or sound first.');
    cmAnim:
      if not ed.SelectionAnimatable then
        ShowMessage('Select one whole group, or objects that are not in a group (a part of a group cannot be animated alone).')
      else
      begin
        ans := ed.SelectedAnims;
        cand := TStringList.Create;
        cobj := TList.Create;
        try
          ed.TriggerCandidates(cand, cobj);
          for ac := Low(TAnimClass) to High(TAnimClass) do
          begin
            if ans[ac].Effect = aeNone then apos[ac] := ed.AnimCount + 1 else apos[ac] := Max(1, ans[ac].Order);
            ptrig[ac] := 0;
            if ans[ac].Trigger <> 0 then
              for ci := 0 to cobj.Count - 1 do
                if TSlideObject(cobj[ci]).Uid = ans[ac].Trigger then ptrig[ac] := ci + 1;
          end;
          if AnimationDialog(Self, ans, apos, ptrig, cand, ed.AnimCount, (ed.SelectedObject <> nil) and (ed.SelectedObject.Kind = okText) and
            (ed.SelectedObject.Text <> nil), (ed.SelCount = 1) or ed.SelectionIsGroup) then
          begin
            for ac := Low(TAnimClass) to High(TAnimClass) do
              if ptrig[ac] > 0 then ans[ac].Trigger := ed.EnsureUid(TSlideObject(cobj[ptrig[ac] - 1])) else ans[ac].Trigger := 0;
            ed.SetAnims(ans, [apos[acEntrance], apos[acEmphasis], apos[acExit], apos[acPath]]);
            t.Modified := True;
            UpdateAll;
          end;
        finally
          cobj.Free;
          cand.Free;
        end;
      end;
    cmCrop:
      if ed.SelectedPicture <> nil then
      begin
        cr[0] := ed.SelectedPicture.CropL; cr[1] := ed.SelectedPicture.CropT;
        cr[2] := ed.SelectedPicture.CropR; cr[3] := ed.SelectedPicture.CropB;
        if CropDialog(Self, cr) then begin ed.SetCrop(cr[0], cr[1], cr[2], cr[3]); t.Modified := True; UpdateAll; end;
      end
      else ShowMessage('Select a picture first.');
    cmRotReset: begin ed.RotateSelected(0, False); t.Modified := True; UpdateAll; end;
    cmFlipH, cmFlipV: begin ed.FlipSelected(Cmd = cmFlipH); t.Modified := True; UpdateAll; end;
    cmResetPlace: begin ed.ResetToLayout; t.Modified := True; UpdateAll; end;
    cmMasterEnter..cmPhNumber, cmPhDate: MasterCommand(Cmd);
    cmMasterUse..cmMasterDelete: MasterAdmin(Cmd);
    cmMasterText, cmMasterDark: MasterCommand(Cmd);
    cmHelperEdit: EditHelperText;
    cmHelperManage: ManageHelpers;
    cmAutofit: begin ed.SetAutofit(not ed.AutofitOn); t.Modified := True; UpdateAll; end;
    cmSelectAll: begin FCanvas.EndEdit; ed.SelectAll; FCanvas.Refresh; end;
    cmAlignL: begin ed.AlignSelected(amLeft); t.Modified := True; UpdateAll; end;
    cmAlignC: begin ed.AlignSelected(amCenter); t.Modified := True; UpdateAll; end;
    cmAlignR: begin ed.AlignSelected(amRight); t.Modified := True; UpdateAll; end;
    cmAlignT: begin ed.AlignSelected(amTop); t.Modified := True; UpdateAll; end;
    cmAlignM: begin ed.AlignSelected(amMiddle); t.Modified := True; UpdateAll; end;
    cmAlignB: begin ed.AlignSelected(amBottom); t.Modified := True; UpdateAll; end;
    cmDistH: begin ed.DistributeSelected(True); t.Modified := True; UpdateAll; end;
    cmDistV: begin ed.DistributeSelected(False); t.Modified := True; UpdateAll; end;
    cmCut:
      if ActiveControl = FSorter then Run(cmSlideCut)
      else begin FCanvas.Clip('x'); t.Modified := True; UpdateAll; end;
    cmCopy:
      if ActiveControl = FSorter then Run(cmSlideCopy) else FCanvas.Clip('c');
    cmPaste:
      if ActiveControl = FSorter then Run(cmSlidePaste)
      else begin FCanvas.Clip('v'); t.Modified := True; UpdateAll; end;
    cmLeft: FCanvas.ApplyAlign(pgLeft);
    cmCenter: FCanvas.ApplyAlign(pgCenter);
    cmRight: FCanvas.ApplyAlign(pgRight);
    cmTextColor:
      if FCanvas.TextTarget <> nil then
      begin
        FPalette.SetThemeColors(t.Deck.Theme.Colors);
        FPalette.Popup(Self, ClientToScreen(Point(FBar2.Left + S_(530), FBar2.Top + FBar2.Height)), 'Automatic');
      end;
    cmBold: if FCanvas.ToggleFlag(ffBold) then t.Modified := True;
    cmItalic: if FCanvas.ToggleFlag(ffItalic) then t.Modified := True;
    cmUnderline: if FCanvas.ToggleFlag(ffUnderline) then t.Modified := True;
    cmLink:
      if FCanvas.TextTarget <> nil then
      begin
        cur := FCanvas.LinkAtSelection;
        url := cur;
        ltext := '';
        case LinkDialog(Self, url, ltext, not FCanvas.HasSelection and (cur = '') and (FCanvas.EditDoc <> nil), cur <> '') of
          lrOk: if FCanvas.SetLinkTarget(url, ltext) then t.Modified := True;
          lrRemove: if FCanvas.SetLinkTarget('', '') then t.Modified := True;
        end;
      end;
    cmStyles:
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        StyleThemeOn := True;
        for i := 0 to 7 do StyleThemeColors[i] := t.Deck.Theme.Colors[i];
        if StyleDialogEdit(Self, t.Deck.Styles, sheet, renames) then
        begin
          ed.Push;
          t.Deck.ApplyStyleSheet(sheet, renames);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmSecAdd..cmSecRemove: SectionCommand(Cmd);
    cmTransition:
      if (t.Session <> nil) or (ed.CurrentSlide = nil) then FNotice := 'Not in the master view'
      else
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        tc.Kind := ed.CurrentSlide.TransKind;
        tc.Dir := ed.CurrentSlide.TransDir;
        tc.Speed := ed.CurrentSlide.TransSpeed;
        tc.AdvanceSecs := ed.CurrentSlide.AdvanceSecs;
        tc.AllSlides := False;
        if TransitionDialog(Self, tc) then
        begin
          ed.SetTransition(tc.Kind, tc.Dir, tc.Speed, tc.AdvanceSecs, tc.AllSlides);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmShowPresenter:
      begin
        FPresenterView := not FPresenterView;
        FMenu.SetChecked(Ord(cmShowPresenter), FPresenterView);
      end;
    cmAnimPreview:
      if t.Session <> nil then FNotice := 'Leave the master view first'
      else if not HasAnim(ed.CurrentSlide) then FNotice := 'This slide has no animation'
      else
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        RunSlideShow(Self, t.Deck, ed.SlideIndex, False, True);
        UpdateAll;
      end;
    cmRehearse:
      if t.Session <> nil then FNotice := 'Leave the master view first'
      else
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        if RehearseTimings(Self, t.Deck, FPresenterView) then t.Modified := True;
        UpdateAll;
      end;
    cmShowStart, cmShowCurrent:
      if t.Session <> nil then FNotice := 'Leave the master view first'
      else
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        RunSlideShow(Self, t.Deck, IfThen(Cmd = cmShowStart, 0, ed.SlideIndex), FPresenterView);
        UpdateAll;
      end;
    cmAbout:
      begin
        CloseFlatPopups;
        AboutDialog(Self, VERSION, 'mkpresent', 'github.com/mythicalkingdom/mkpresent',
          'A presentation program for church and teaching slides. Saves OpenDocument presentations (.odp), ' +
          'imports and exports Markdown outlines, exports PDF. Drawn with BGRABitmap and BGRAControls on Lazarus.');
      end;
    cmHeaderFooter:
      if (t.Session <> nil) or (ed.CurrentSlide = nil) then FNotice := 'Not in the master view'
      else
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        t.Deck.FooterItems(ed.CurrentSlide, fc.Number, fc.Date, fc.Footer, fc.FooterText);
        fc.AllSlides := False;
        if FooterDialog(Self, t.Deck.LayoutHas(ed.CurrentSlide, 'number'), t.Deck.LayoutHas(ed.CurrentSlide, 'date'),
          t.Deck.LayoutHas(ed.CurrentSlide, 'footer'), fc) then
        begin
          ed.HeaderFooter(fc.Number, fc.Date, fc.Footer, fc.FooterText, fc.AllSlides);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmFieldNumber, cmFieldDate:
      if FCanvas.EditDoc = nil then FNotice := 'Click into a text frame first (or put the number in a layout: Master > Add Slide Number Placeholder)'
      else
      begin
        if Cmd = cmFieldNumber then FCanvas.InsertField(fkPage) else FCanvas.InsertField(fkDate);
        t.Modified := True;
      end;
    cmShapeFill, cmShapeLine:
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        cc.None := False;
        cc.Slot := -1;
        cc.Color := $FFFFFF;
        if (ed.SelectedObject <> nil) and (ed.SelectedObject.Kind in ShapeKinds) then
          if Cmd = cmShapeFill then
          begin
            cc.Slot := ed.SelectedObject.FillSlot;
            cc.Color := ed.SelectedObject.FillColor;
            cc.None := not ed.SelectedObject.HasFill;
          end
          else
          begin
            cc.Slot := ed.SelectedObject.LineSlot;
            cc.Color := ed.SelectedObject.LineColor;
            cc.None := not ed.SelectedObject.HasLine;
          end;
        if ColorChoiceDialog(Self, 'Shape Fill or Outline', t.Deck.Theme, True, cc, cc2) then
        begin
          ed.SetShapeColor(Cmd = cmShapeFill, cc2.Slot, cc2.Color, cc2.None);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmLineStyle:
      begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        lwpt := 2;
        ldash := ldSolid;
        if (ed.SelectedObject <> nil) and (ed.SelectedObject.Kind in ShapeKinds) then
        begin
          lwpt := ed.SelectedObject.LineWidth * 72 / 2540;
          ldash := ed.SelectedObject.LineDash;
        end;
        if ed.SelCount = 0 then FNotice := 'Select a shape or line first'
        else if LineStyleDialog(Self, lwpt, ldash) then
        begin
          ed.SetLineStyle(Round(lwpt * 2540 / 72), ldash);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmTheme:
      if t.Session <> nil then FNotice := 'Close the master view first (Master > Apply and Close Master View)'
      else begin
        FCanvas.EndEdit;
        CloseFlatPopups;
        nt := t.Deck.Theme;
        if ThemeEditDialog(Self, nt) and not ThemeEqual(nt, t.Deck.Theme) then
        begin
          ed.Push;
          ApplyTheme(t.Deck, nt);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmDark:
      begin
        PutSetting('dark', IntToStr(Ord(not Dark)));
        ApplyThemeColors(not Dark);
        Color := Theme.Bg;
        FBar.Color := Theme.Bg;
        FBar2.Color := Theme.Bg;
        FNotes.Color := Theme.Panel;
        FNotes.Font.Color := Theme.Text;
        FMenu.ApplyTheme;
        FLayoutBox.ApplyTheme;
        FStyleBox.ApplyTheme;
        FCharBox.ApplyTheme;
        FFontBox.ApplyTheme;
        FSizeBox.ApplyTheme;
        FStatus.DiscardBitmap;
        FTabBar.DiscardBitmap;
        FSorter.Refresh;
        FCanvas.Refresh;
      end;
  end;
  SyncMasterView;
  UpdateStatus;
end;

{ ===================================================================== view }

procedure TMainForm.UpdateAll;
var
  t: TDeckTab;
begin
  t := Tab;
  if t = nil then Exit;
  t.Ed.OnChange := @EdChanged;
  FCanvas.Refresh;
  FSorter.Refresh;
  FSorter.ScrollToCurrent;
  FillStyleBox;
  LoadNotes;
  FTabBar.SetTab(FCur, t.Caption, t.Modified);
  UpdateTitle;
  UpdateStatus;
  CanvasSelection(nil);
end;

procedure TMainForm.UpdateTitle;
begin
  if Tab = nil then Exit;
  Caption := Tab.Caption + ' - mkpresent';
  FMenu.SaveShown := True;
  FMenu.SaveAlert := Tab.Modified;
end;

procedure TMainForm.UpdateStatus;
var
  t: TDeckTab;
  s: string;
begin
  t := Tab;
  if t = nil then Exit;
  s := 'Slide ' + IntToStr(t.Ed.SlideIndex + 1) + ' of ' + IntToStr(t.Deck.SlideCount);
  if t.Session <> nil then
    if t.Ed.SlideIndex = 0 then s := 'MASTER VIEW: master of every slide' else s := 'MASTER VIEW: layout ' + t.Ed.CurrentSlide.Layout;
  if t.Ed.CurrentSlide <> nil then s := s + '   ' + t.Ed.CurrentSlide.Layout;
  if FNotice <> '' then s := s + '   -   ' + FNotice;
  FStatus.LeftText := s;
  FStatus.RightText := Format('%.0f x %.0f mm', [t.Deck.Width / 100, t.Deck.Height / 100]);
end;

procedure TMainForm.CanvasChanged(Sender: TObject);
begin
  if Tab = nil then Exit;
  Tab.Modified := True;
  SyncMasterView;
  FSorter.RefreshOne(Tab.Ed.SlideIndex);
  FTabBar.SetTab(FCur, Tab.Caption, True);
  UpdateTitle;
end;

procedure TMainForm.CanvasSelection(Sender: TObject);
var
  i: Integer;
begin
  if (Tab = nil) or (Tab.Ed.CurrentSlide = nil) then Exit;
  if (CurMaster <> nil) and (CurMaster.Name <> FLayoutFor) and (Tab.Session = nil) then FillLayoutBox;
  FSyncing := True;
  i := FLayoutBox.Items.IndexOf(Tab.Ed.CurrentSlide.Layout);
  FLayoutBox.ItemIndex := i;
  FSyncing := False;
  FSorter.RefreshOne(Tab.Ed.SlideIndex);
  FMenu.SetChecked(Ord(cmAutofit), Tab.Ed.AutofitOn);
end;

procedure TMainForm.SorterSelect(Sender: TObject);
begin
  FCanvas.EndEdit;
  LoadNotes;
  FCanvas.Refresh;
  UpdateStatus;
  CanvasSelection(nil);
end;

{ the menu of a right click on a slide: the same commands as the Slide menu }
procedure TMainForm.SorterContext(Sender: TObject);
const
  Cmds: array[0..11] of TCmd = (cmNewSlide, cmDupSlide, cmSlideCut, cmSlideCopy, cmSlidePaste, cmDelSlide, cmHide, cmSlideUp, cmSlideDown, cmSecAdd, cmTransition, cmShowCurrent);
  Caps: array[0..11] of string = ('New Slide', 'Duplicate Slide', 'Cut Slide', 'Copy Slide', 'Paste Slide', 'Delete Slide', 'Hide / Show Slide', 'Move Slide Up', 'Move Slide Down',
    'Add Section Here...', 'Transition...', 'Play From This Slide');
var
  i: Integer;
begin
  FCanvas.EndEdit;
  CloseFlatPopups;
  FCtxItems.Clear;
  for i := 0 to High(Cmds) do FCtxItems.AddObject(Caps[i], TObject(PtrInt(Ord(Cmds[i]))));
  FCtxList.Popup(Self, Mouse.CursorPos, S_(210), FCtxItems, -1);
end;

procedure TMainForm.SorterPick(Sender: TObject);
begin
  if (FCtxList.Picked >= 0) and (FCtxList.Picked < FCtxItems.Count) then
    Run(TCmd(PtrInt(FCtxItems.Objects[FCtxList.Picked])));
end;

procedure TMainForm.SorterSection(Sender: TObject);
begin
  SectionCommand(cmSecRename);
end;

{ the section of the current slide is the one that began at or before it }
procedure TMainForm.SectionCommand(Cmd: TCmd);
var
  t: TDeckTab;
  i, start: Integer;
  nm: string;
begin
  t := Tab;
  if (t = nil) or (t.Session <> nil) or (t.Ed.CurrentSlide = nil) then Exit;
  start := -1;
  for i := t.Ed.SlideIndex downto 0 do
    if t.Deck.Slides[i].Section <> '' then begin start := i; Break; end;
  case Cmd of
    cmSecAdd:
      begin
        nm := '';
        if InputQuery('Add Section', 'Name of the section that starts at this slide', nm) and (Trim(nm) <> '') then
          t.Ed.SetSection(t.Ed.SlideIndex, nm);
      end;
    cmSecRename:
      if start < 0 then FNotice := 'This slide is not in a section'
      else
      begin
        nm := t.Deck.Slides[start].Section;
        if InputQuery('Rename Section', 'Name of the section', nm) and (Trim(nm) <> '') then t.Ed.SetSection(start, nm);
      end;
    cmSecRemove:
      if start < 0 then FNotice := 'This slide is not in a section'
      else t.Ed.SetSection(start, '');
  end;
  t.Modified := True;
  UpdateAll;
end;

procedure TMainForm.SorterMoved(Sender: TObject);
begin
  Tab.Modified := True;
  UpdateAll;
end;

procedure TMainForm.LayoutPicked(Sender: TObject);
begin
  if FSyncing or (Tab = nil) or (FLayoutBox.ItemIndex < 0) then Exit;
  FCanvas.EndEdit;
  Tab.Ed.ChangeLayout(FLayoutBox.Items[FLayoutBox.ItemIndex]);
  Tab.Modified := True;
  UpdateAll;
  FCanvas.SetFocus;
end;

{ ===================================================================== master view }

{ the tab's deck and editor are exchanged for those of a scratch deck (see uMasterEdit): every command of the editor
  then works on the layouts as it does on slides }
procedure TMainForm.EnterMaster;
var
  t: TDeckTab;
begin
  t := Tab;
  if (t = nil) or (t.Session <> nil) or (t.Deck.MasterCount = 0) then Exit;
  FCanvas.EndEdit;
  t.Session := TMasterSession.Create(t.Deck, Max(t.Deck.MasterIndex(CurMaster.Name), 0));
  t.RealDeck := t.Deck;
  t.RealEd := t.Ed;
  t.Deck := t.Session.Scratch;
  t.Ed := TDeckEditor.Create(t.Deck);
  t.Ed.ClearUndo;
  t.Ed.SlideIndex := 0;
  FCanvas.SetEditor(t.Ed);
  FSorter.SetEditor(t.Ed);
  FLayoutBox.Enabled := False;
  FMenu.SetChecked(Ord(cmMasterDark), t.Session.IsDark);
  FNotice := 'Master view: slide 1 is the master (background, shapes on every slide), the others are the layouts';
  UpdateAll;
end;

procedure TMainForm.LeaveMaster(Apply: Boolean);
var
  t: TDeckTab;
  i: Integer;
begin
  t := Tab;
  if (t = nil) or (t.Session = nil) then Exit;
  FCanvas.EndEdit;
  if Apply then
  begin
    t.Session.SyncDecor;
    t.RealEd.Push;
    t.Session.Commit;
    t.RealDeck.SyncStyles;
    t.Modified := True;
  end;
  t.Session.Free;
  t.Session := nil;
  t.Ed.Free;
  t.Deck := t.RealDeck;
  t.Ed := t.RealEd;
  t.RealDeck := nil;
  t.RealEd := nil;
  FCanvas.SetEditor(t.Ed);
  FSorter.SetEditor(t.Ed);
  FLayoutBox.Enabled := True;
  FillLayoutBox;
  if Apply then FNotice := 'Master and layouts changed' else FNotice := '';
  UpdateAll;
end;

{ the decor edited on slide 1 has to reach the layout slides, which show it }
procedure TMainForm.SyncMasterView;
begin
  if (Tab = nil) or (Tab.Session = nil) then Exit;
  if Tab.Ed.SlideIndex = 0 then
  begin
    Tab.Session.SyncDecor;
    FSorter.Refresh;
  end;
end;

procedure TMainForm.MasterCommand(Cmd: TCmd);
var
  t: TDeckTab;
  nm: string;
  li: Integer;
  cc, cc2: TColorChoice;
  kind: string;
begin
  t := Tab;
  if t = nil then Exit;
  CloseFlatPopups;
  if Cmd = cmMasterEnter then begin EnterMaster; Exit; end;
  if t.Session = nil then
  begin
    FNotice := 'Choose Master > Edit Master and Layouts first';
    Exit;
  end;
  li := t.Session.LayoutOfSlide(t.Ed.SlideIndex);
  case Cmd of
    cmMasterApply: LeaveMaster(True);
    cmMasterCancel: LeaveMaster(False);
    cmLayoutNew:
      if li >= 0 then
      begin
        nm := t.Session.LayoutName(li);
        if InputQuery('New Layout', 'Name of the new layout', nm) then
        begin
          t.Ed.Push;
          li := t.Session.AddLayout(nm, li);
          t.Ed.SlideIndex := t.Session.SlideOfLayout(li);
          t.Modified := True;
          UpdateAll;
        end;
      end
      else FNotice := 'Go to a layout first (slide 1 is the master itself)';
    cmLayoutRename:
      if li >= 0 then
      begin
        nm := t.Session.LayoutName(li);
        if InputQuery('Rename Layout', 'Name of the layout', nm) then
        begin
          t.Ed.Push;
          t.Session.RenameLayout(li, nm);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmLayoutDelete:
      if (li >= 0) and (t.Session.LayoutCount > 1) then
      begin
        t.Ed.Push;
        t.Session.DeleteLayout(li);
        t.Ed.SlideIndex := Min(t.Ed.SlideIndex, t.Deck.SlideCount - 1);
        t.Modified := True;
        UpdateAll;
      end;
    cmMasterBg:
      begin
        cc.None := False;
        cc.Slot := t.Session.BackgroundSlot;
        cc.Color := t.Session.Background;
        if ColorChoiceDialog(Self, 'Background', t.Deck.Theme, False, cc, cc2) then
        begin
          t.Ed.Push;
          t.Session.SetBackground(cc2.Color, cc2.Slot);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmMasterText:
      begin
        cc.None := not t.Session.TextColorOn;
        cc.Slot := t.Session.TextColorSlot;
        cc.Color := t.Session.TextColor;
        if ColorChoiceDialog(Self, 'Text colour of this master (None: the colours of the styles)', t.Deck.Theme, True, cc, cc2) then
        begin
          t.Ed.Push;
          t.Session.SetTextColor(not cc2.None, cc2.Color, cc2.Slot);
          t.Modified := True;
          UpdateAll;
        end;
      end;
    cmMasterDark:
      begin
        t.Ed.Push;
        t.Session.SetDark(not t.Session.IsDark);
        FMenu.SetChecked(Ord(cmMasterDark), t.Session.IsDark);
        t.Modified := True;
        UpdateAll;
      end;
    cmPhTitle, cmPhSubtitle, cmPhBody, cmPhFooter, cmPhNumber, cmPhDate:
      if li >= 0 then
      begin
        case Cmd of
          cmPhTitle: kind := 'title';
          cmPhSubtitle: kind := 'subtitle';
          cmPhBody: kind := 'body';
          cmPhFooter: kind := 'footer';
          cmPhDate: kind := 'date';
        else kind := 'number';
        end;
        t.Ed.Push;
        t.Session.AddPlaceholder(li, kind);
        t.Modified := True;
        UpdateAll;
      end
      else FNotice := 'Placeholders belong to a layout: go to one first';
  end;
  UpdateStatus;
end;

{ ===================================================================== helpers }

function TMainForm.HelpersPath: string;
begin
  Result := GetAppConfigDir(False) + 'helpers.txt';
end;

procedure TMainForm.HelperWait;
begin
  Application.ProcessMessages;
end;

procedure TMainForm.LoadHelpers;
var
  i: Integer;
  info: THelperInfo;
  err: string;
begin
  HelperProgram := 'mkpresent';
  FHelperKeys := TStringList.Create;
  FHelperCmds := TStringList.Create;
  SetLength(FHelpers, 0);
  try
    ReadHelperConfig(HelpersPath, FHelperCmds, FHelperKeys);
  except
    Exit;
  end;
  for i := 0 to FHelperCmds.Count - 1 do
    if DescribeHelper(FHelperCmds[i], info, err) and (Length(info.Actions) > 0) and (Length(FHelpers) < 20) then
    begin
      SetLength(FHelpers, Length(FHelpers) + 1);
      FHelpers[High(FHelpers)] := info;
    end;
end;

function KeyOwner(const Keys: TStringList; const Owner: string): string;
var
  i, k: Integer;
begin
  Result := '';
  for i := 0 to Keys.Count - 1 do
  begin
    k := Pos('|', Keys[i]);
    if (k > 0) and (Copy(Keys[i], k + 1, MaxInt) = Owner) then Exit(Copy(Keys[i], 1, k - 1));
  end;
end;

procedure TMainForm.AddHelperMenu;
var
  h, a, cmd: Integer;
  combo: string;
  vk: Word;
  sh: TShiftState;
begin
  FMenu.AddMenu('Helpers', 'P');
  if (Length(FHelpers) = 0) and (FHelperCmds.Count = 0) then
  begin
    FMenu.AddItem('Helper Programs...', Ord(cmHelperManage));
    Exit;
  end;
  for h := 0 to High(FHelpers) do
    for a := 0 to Min(99, High(FHelpers[h].Actions)) do
    begin
      vk := 0;
      sh := [];
      combo := KeyOwner(FHelperKeys, FHelpers[h].Name + '/' + FHelpers[h].Actions[a].Id);
      if combo = '' then combo := FHelpers[h].Actions[a].Key;
      if (combo <> '') and ParseShortcut(combo, vk, sh) and FMenu.FindShortcut(vk, sh, cmd) then vk := 0;
      if (combo <> '') and (vk = 0) then sh := [];
      FMenu.AddItem(FHelpers[h].Actions[a].Caption, HelperCmdBase + h * 100 + a, vk, sh);
    end;
  FMenu.AddSep;
  FMenu.AddItem('Edit Helper Text...', Ord(cmHelperEdit));
  FMenu.AddItem('Helper Programs...', Ord(cmHelperManage));
end;

function TMainForm.HelperKeyCheck(const Combo, Who: string): string;
var
  vk: Word;
  sh: TShiftState;
  cmd, h, a: Integer;
begin
  Result := '';
  if not ParseShortcut(Combo, vk, sh) then Exit('not a key; use Ctrl, Alt or Shift with a letter, digit or F1-F12');
  if FMenu.FindShortcut(vk, sh, cmd) then
  begin
    for h := 0 to High(FHelpers) do
      for a := 0 to High(FHelpers[h].Actions) do
        if (cmd = HelperCmdBase + h * 100 + a) and (FHelpers[h].Name + '/' + FHelpers[h].Actions[a].Id = Who) then Exit;
    Exit('already used by a menu item');
  end;
  if (sh = [ssCtrl]) and (vk in [VK_C, VK_V, VK_X, VK_Z, VK_A, VK_Q]) then Exit('a standard editing key');
end;

{ run an action: new slides (or text in the frame being edited), or (Edit) again on what it inserted }
procedure TMainForm.RunHelperAction(HelperIdx, ActionIdx: Integer; Edit: Boolean);
var
  res: THelperResult;
  info: THelperInfo;
  mode, src, layouts: string;
  first, last, cnt, k: Integer;
  t: TDeckTab;
  doc: TRichDoc;
  names: TStringList;
  m: TMaster;
  slideInfo: string;
  fs, ls: Integer;
begin
  if (HelperIdx < 0) or (HelperIdx > High(FHelpers)) then Exit;
  info := FHelpers[HelperIdx];
  if (ActionIdx < 0) or (ActionIdx > High(info.Actions)) then Exit;
  t := Tab;
  if t = nil then Exit;
  CloseFlatPopups;
  mode := 'new';
  src := '';
  first := 0;
  last := -1;
  fs := 0;
  ls := -1;
  doc := FCanvas.EditDoc;
  if Edit then
  begin
    mode := 'edit';
    if doc <> nil then
    begin
      SourceRange(doc, FCanvas.CaretPara, first, last);
      src := doc.ParaSource(FCanvas.CaretPara);
    end
    else if not SourceSlideRange(t.Deck, t.Ed.SlideIndex, fs, ls, src) then
    begin
      FNotice := 'This slide has no text from a helper';
      UpdateStatus;
      Exit;
    end;
  end;
  { which layouts there are, for a helper that chooses its own }
  layouts := '';
  m := CurMaster;
  for k := 0 to High(m.Layouts) do
  begin
    if k > 0 then layouts := layouts + ',';
    layouts := layouts + '"' + m.Layouts[k].Name + '"';
  end;
  slideInfo := '{"index":' + IntToStr(t.Ed.SlideIndex) + ',"layouts":[' + layouts + ']}';
  HelperSlideInfo := slideInfo;
  Screen.Cursor := crHourGlass;
  try
    if not RunHelper(t.Deck.Styles, info, info.Actions[ActionIdx].Id, mode, FCanvas.SelectionText, src, @HelperWait, res) then
    begin
      if res.Error <> '' then ShowMessage(info.Name + ': ' + res.Error);
      Exit;
    end;
  finally
    Screen.Cursor := crDefault;
    HelperSlideInfo := '';
  end;
  if res.Cancelled then Exit;
  t.Deck.SyncStyles;
  if (doc <> nil) and (Length(res.Paras) > 0) then
  begin
    { into the frame being edited }
    if FCanvas.InsertHelperParas(res.Paras, first, last - first + 1) then t.Modified := True;
  end
  else
  begin
    FCanvas.EndEdit;
    if not Edit then
    begin
      names := TStringList.Create;
      try
        for k := 0 to High(m.Layouts) do names.Add(m.Layouts[k].Name);
        if (Length(res.Slides) = 0) and (Length(res.Paras) > 1) then
          if not SplitDialog(Self, FSplitOpt, names) then Exit;
      finally
        names.Free;
      end;
    end;
    t.Ed.Push;
    if Edit then
    begin
      { the slides of the passage are made again where they were }
      for k := ls downto fs do t.Deck.DeleteSlide(k);
      cnt := 0;
      if not InsertHelperSlides(t.Deck, fs, res, FSplitOpt, cnt) then Exit;
      t.Ed.SlideIndex := fs;
    end
    else
    begin
      if not InsertHelperSlides(t.Deck, t.Ed.SlideIndex + 1, res, FSplitOpt, cnt) then Exit;
      t.Ed.SlideIndex := t.Ed.SlideIndex + 1;
    end;
    t.Modified := True;
  end;
  FNotice := 'Inserted by ' + info.Name;
  if res.Notice <> '' then FNotice := res.Notice;
  UpdateAll;
end;

procedure TMainForm.EditHelperText;
var
  src, h, a, d: string;
  i, j, f, l: Integer;
  doc: TRichDoc;
begin
  src := '';
  doc := FCanvas.EditDoc;
  if doc <> nil then src := doc.ParaSource(FCanvas.CaretPara)
  else SourceSlideRange(Tab.Deck, Tab.Ed.SlideIndex, f, l, src);
  if not ParseSource(src, h, a, d) then
  begin
    FNotice := 'There is no text from a helper here';
    UpdateStatus;
    Exit;
  end;
  for i := 0 to High(FHelpers) do
    if FHelpers[i].Name = h then
      for j := 0 to High(FHelpers[i].Actions) do
        if FHelpers[i].Actions[j].Id = a then
        begin
          if not FHelpers[i].Actions[j].CanEdit then begin FNotice := 'That helper cannot edit its text again'; UpdateStatus; Exit; end;
          RunHelperAction(i, j, True);
          Exit;
        end;
  FNotice := 'The helper "' + h + '" is not set up on this computer (Helpers > Helper Programs...)';
  UpdateStatus;
end;

procedure TMainForm.ManageHelpers;
var
  cmds, keys: TStringList;
begin
  CloseFlatPopups;
  cmds := TStringList.Create;
  keys := TStringList.Create;
  try
    cmds.Assign(FHelperCmds);
    keys.Assign(FHelperKeys);
    if HelperDialog(Self, cmds, keys, @HelperKeyCheck) then
    begin
      try
        ForceDirectories(ExtractFilePath(HelpersPath));
        WriteHelperConfig(HelpersPath, cmds, keys);
        FNotice := 'Helpers saved: they appear in the Helpers menu the next time mkpresent starts';
      except
        on E: Exception do ShowMessage('Could not save the helpers: ' + E.Message);
      end;
    end;
  finally
    cmds.Free;
    keys.Free;
  end;
  UpdateStatus;
end;

procedure TMainForm.FillStyleBox;
var
  i: Integer;
  d: TStyleDef;
begin
  FStyleBox.Items.Clear;
  FCharBox.Items.Clear;
  FCharBox.Items.Add(NoCharStyle);
  if Tab = nil then Exit;
  for i := 0 to Tab.Deck.Styles.StyleCount - 1 do
  begin
    d := Tab.Deck.Styles.StyleAt(i);
    if d.Kind = skParagraph then FStyleBox.Items.Add(d.Name) else FCharBox.Items.Add(d.Name);
  end;
end;

procedure TMainForm.StyleSelect(Sender: TObject);
begin
  if FSyncing or (FStyleBox.ItemIndex < 0) then Exit;
  FCanvas.ApplyParaStyle(FStyleBox.Items[FStyleBox.ItemIndex]);
  FCanvas.SetFocus;
end;

procedure TMainForm.CharStyleSelect(Sender: TObject);
begin
  if FSyncing or (FCharBox.ItemIndex < 0) then Exit;
  if FCharBox.ItemIndex = 0 then FCanvas.ApplyCharStyle('') else FCanvas.ApplyCharStyle(FCharBox.Items[FCharBox.ItemIndex]);
  FCanvas.SetFocus;
end;

procedure TMainForm.FontSelect(Sender: TObject);
begin
  if FSyncing or (FFontBox.Text = '') then Exit;
  FCanvas.ApplyChar(PropsFont(FFontBox.Text));
  FCanvas.SetFocus;
end;

procedure TMainForm.SizeSelect(Sender: TObject);
var
  v: Double;
begin
  if FSyncing then Exit;
  if TryStrToFloat(StringReplace(FSizeBox.Text, ',', '.', []), v, DefaultFormatSettings) and (v >= 4) and (v <= 400) then
  begin
    FCanvas.ApplyChar(PropsSize(Round(v * 2)));
    FCanvas.SetFocus;
  end;
end;

procedure TMainForm.ColorPicked(Sender: TObject);
var
  cd: TColorDialog;
begin
  case FPalette.Kind of
    pkColor: FCanvas.ApplyChar(PropsColor(FPalette.Color));
    pkTheme: FCanvas.ApplyChar(PropsThemeColor(FPalette.Slot, FPalette.Color));
    pkNone: FCanvas.ApplyChar(PropsColor(0), [cfColor]);
    pkMore:
      begin
        cd := TColorDialog.Create(Self);
        try
          if cd.Execute then
            FCanvas.ApplyChar(PropsColor(((cd.Color and $FF) shl 16) or (cd.Color and $FF00) or ((cd.Color shr 16) and $FF)));
        finally
          cd.Free;
        end;
      end;
  end;
  FCanvas.SetFocus;
end;

procedure TMainForm.FormatState(Sender: TObject);
var
  a: TCharAttrs;
  sn: string;
begin
  if FBtnB = nil then Exit;
  FSyncing := True;
  try
    if FCanvas.AttrsAtCaret(a) then
    begin
      FFontBox.Text := a.FontName;
      if Odd(a.SizeHalfPt) then FSizeBox.Text := FormatFloat('0.0', a.SizeHalfPt / 2) else FSizeBox.Text := IntToStr(a.SizeHalfPt div 2);
      FBtnB.Down := ffBold in a.Flags;
      FBtnI.Down := ffItalic in a.Flags;
      FBtnU.Down := ffUnderline in a.Flags;
      sn := FCanvas.ParaStyleAtCaret;
      FStyleBox.ItemIndex := FStyleBox.Items.IndexOf(sn);
      if FStyleBox.ItemIndex < 0 then FStyleBox.Text := sn;
      sn := FCanvas.CharStyleAtCaret;
      if sn = '' then FCharBox.ItemIndex := 0 else FCharBox.ItemIndex := FCharBox.Items.IndexOf(sn);
    end
    else
    begin
      FBtnB.Down := False; FBtnI.Down := False; FBtnU.Down := False;
      FStyleBox.ItemIndex := -1;
      FCharBox.ItemIndex := -1;
      FFontBox.Text := '';
      FSizeBox.Text := '';
    end;
  finally
    FSyncing := False;
  end;
end;

procedure TMainForm.LoadNotes;
var
  s: TSlide;
begin
  FSyncing := True;
  try
    s := nil;
    if Tab <> nil then s := Tab.Ed.CurrentSlide;
    FNotes.Enabled := s <> nil;
    if s <> nil then FNotes.Lines.Text := StringReplace(UTF8Encode(s.Notes.PlainText), #10, LineEnding, [rfReplaceAll])
    else FNotes.Lines.Text := '';
  finally
    FSyncing := False;
  end;
end;

procedure TMainForm.NotesEnter(Sender: TObject);
begin
  FNotesPushed := False;        { the first change after the notes got the focus is one undo step }
end;

procedure TMainForm.NotesChange(Sender: TObject);
var
  s: TSlide;
  txt: string;
begin
  if FSyncing or (Tab = nil) then Exit;
  s := Tab.Ed.CurrentSlide;
  if s = nil then Exit;
  txt := FNotes.Lines.Text;
  while (Length(txt) >= Length(LineEnding)) and (Copy(txt, Length(txt) - Length(LineEnding) + 1, Length(LineEnding)) = LineEnding) do
    SetLength(txt, Length(txt) - Length(LineEnding));
  txt := StringReplace(txt, LineEnding, #10, [rfReplaceAll]);
  if UTF8Encode(s.Notes.PlainText) = txt then Exit;
  if not FNotesPushed then begin Tab.Ed.Push; FNotesPushed := True; end;
  s.Notes.SetPlainText(UTF8Decode(txt));
  s.Notes.SetParaStyle(0, s.Notes.ParaCount - 1, 'Note');
  s.Notes.ClearUndo;
  Tab.Modified := True;
  FTabBar.SetTab(FCur, Tab.Caption, True);
  UpdateTitle;
end;

procedure TMainForm.OpenForDemo;
begin
end;

end.
