import { ListeningPlayer } from '../model/ListeningPlayer';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { Api, AuthBody, MobileBody, FeedbackBody, RemoveBody, encrypt } from '../model/Api';
import { User, Course, Category, Study, Segment, Records, CategoryBody, CategoryIDBody, IDBody, KindBody, CurriculumIDBody, ThumbBody, CollectionBody, SpecializeBody, SaveRecordsBody, VIPBody, courseTitle, boundedSeek, validSegment, toggleActive, activeAfterDelete } from '../model/Models';
import { Downloads, DownloadEntry } from '../model/Downloads';
import { privacyText } from '../model/Privacy';

PersistentStorage.persistProp('nightMode', false);

@Builder
function dialogCancelButton(close: () => void) {
  Button('取消', { type: ButtonType.Normal }).backgroundColor(Color.Transparent)
    .fontColor($r('app.color.text_secondary')).onClick(close)
}

@CustomDialog
struct AccountConfirmation {
  controller: CustomDialogController;
  remove: boolean = false;
  confirm: () => void = () => {};

  build() {
    Column({ space: 12 }) {
      Text(this.remove ? '注销用户' : '登出').fontSize(20).fontWeight(FontWeight.Medium)
      Text(this.remove ? '注销将删除账号，确定继续吗？' : '确定退出当前账号吗？').fontSize(16)
      Row() {
        Column() { dialogCancelButton(() => { this.controller.close(); }) }.layoutWeight(1)
        Divider().vertical(true).height(24).color($r('app.color.divider'))
        Column() {
          Button('确定', { type: ButtonType.Normal }).backgroundColor(Color.Transparent)
            .fontColor($r('app.color.accent_text')).onClick(() => { this.controller.close(); this.confirm(); })
        }.layoutWeight(1)
      }.width('100%')
    }.width('100%').padding(20)
  }
}

@CustomDialog
struct ProfileInputDialog {
  controller: CustomDialogController;
  suggestion: boolean = true;
  submit: (value: string) => void = () => {};
  @State draft: string = '';

  build() {
    Column({ space: 16 }) {
      Text(this.suggestion ? '您的宝贵建议' : '设置 VIP').fontSize(20).fontWeight(FontWeight.Medium)
      if (this.suggestion) {
        TextArea({ placeholder: '请输入建议内容', text: this.draft }).height(150)
          .onChange((value: string) => { this.draft = value; })
      } else {
        TextInput({ placeholder: '请输入用户名', text: this.draft })
          .onChange((value: string) => { this.draft = value; })
      }
      Row({ space: 8 }) {
        dialogCancelButton(() => { this.controller.close(); })
        Button('确定', { type: ButtonType.Normal }).backgroundColor(Color.Transparent).fontColor($r('app.color.accent_text'))
          .enabled(this.draft.trim().length > 0).onClick(() => {
            this.controller.close();
            this.submit(this.draft.trim());
          })
      }.width('100%').justifyContent(FlexAlign.End)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(24)
  }
}

@Entry
@Component
struct Index {
  @StorageLink('nightMode') nightMode: boolean = false;

  onPageShow(): void {
    this.applyTheme(this.nightMode);
  }

  applyTheme(night: boolean): void {
    const context = getContext(this) as common.UIAbilityContext;
    context.getApplicationContext().setColorMode(night ?
      ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
  }
  private api: Api = new Api();
  private downloads: Downloads = new Downloads();
  private controller: ListeningPlayer = new ListeningPlayer();
  private surface: XComponentController = new XComponentController();
  private seekUntil: number = 0;
  private countdownTimer: number = -1;
  @State repeatPassword: string = '';
  @State countdown: number = 0;
  @State privacyRegistration: boolean = false;
  private seriesReturn: string = 'catalog';
  private playerReturn: string = 'series';
  @State ready: boolean = false;
  @State loggedIn: boolean = false;
  @State busy: boolean = false;
  @State notice: string = '';
  @State successMessage: string = '';
  private successTimer: number = -1;
  @State page: string = 'home';
  @State authMode: number = 0;
  @State mobile: string = '';
  @State password: string = '';
  @State username: string = '';
  @State code: string = '';
  @State agreed: boolean = false;
  @State server: string = 'http://47.97.107.100:8090/';
  @State showingPrivacy: boolean = false;
  @State showingVIP: boolean = false;
  @State categories: Category[] = [];
  @State courses: Course[] = [];
  @State episodes: Course[] = [];
  @State seriesTitle: string = '';
  @State search: string = '';
  @State study: Study = {};
  @State user: User = { userId: 0, username: '', vip: 0 };
  private suggestDialog = new CustomDialogController({
    alignment: DialogAlignment.Center,
    builder: ProfileInputDialog({ suggestion: true, submit: (value: string) => {
      this.execute(async () => {
        const body = new FeedbackBody();
        body.userId = this.user.userId;
        body.content = value;
        await this.api.post<Object>('suggest/insert', body);
        this.showSuccess('感谢反馈');
      });
    } })
  });
  private vipDialog = new CustomDialogController({
    alignment: DialogAlignment.Center,
    builder: ProfileInputDialog({ suggestion: false, submit: (value: string) => {
      this.execute(async () => {
        const body = new VIPBody();
        body.username = value;
        await this.api.post<Object>('user/setting/vip', body);
        this.showSuccess('操作成功');
      });
    } })
  });
  @State detail: Course = { id: 0 };
  @State videoURL: string = '';
  @State playhead: number = 0;
  @State duration: number = 0;
  @State playing: boolean = false;
  @State episodeCollected: boolean = false;

  @State abMode: boolean = false;
  @State segments: Segment[] = [];
  @State active: number = -1;
  @State pendingA: number = -1;
  @State recordsReady: boolean = false;
  @State downloaded: DownloadEntry[] = [];
  @State runningIDs: number[] = [];
  @State progressLabel: string = '';
  @State downloadProgress: Record<number, number> = {};
  aboutToAppear(): void {
    this.controller.onStep = (direction: number) => { this.stepSegment(direction); };
    this.controller.onDuration = (duration: number) => { this.duration = duration; };
    this.controller.onPlaying = (playing: boolean) => { this.playing = playing; };
    this.controller.onError = (message: string) => { this.notice = message; };
    this.controller.onEnd = () => { if (this.active >= 0) { this.seek(this.segments[this.active].APos); this.controller.start(); } };
    this.controller.onTime = (seconds: number) => {
      if (Date.now() < this.seekUntil) { return; }
      this.playhead = seconds;
      if (this.playing && this.active >= 0 && seconds >= this.segments[this.active].BPos) { this.seek(this.segments[this.active].APos); }
    };
    this.restoreSession();
  }
  restoreSession(): void {
    this.execute(async () => {
      const context = getContext(this) as common.UIAbilityContext;
      await this.api.init(context); this.server = this.api.baseURL;
      this.downloads.onChange = () => {
        this.downloaded = this.downloads.entries.slice(); this.runningIDs = Array.from(this.downloads.progress.keys());
        const progress: Record<number, number> = {};
        this.runningIDs.forEach((id: number) => { progress[id] = this.downloads.progress.get(id) ?? 0; });
        this.downloadProgress = progress;
        this.progressLabel = this.runningIDs.map((id: number) => id + ': ' + this.downloads.progress.get(id) + '%').join(' · ');
      };
      this.downloads.onError = (message: string) => { this.notice = message; };
      this.downloads.init(context); this.downloads.onChange(); this.loggedIn = this.api.token.length > 0; this.ready = true;
      if (this.api.token) { this.user = await this.api.post<User>('user/info'); this.categories = await this.api.post<Category[]>('dict/selectByKind', new KindBody()); }
    });
  }
  aboutToDisappear(): void {
    clearInterval(this.countdownTimer);
    clearTimeout(this.successTimer);
    this.successMessage = '';
    this.controller.close();
  }
  showSuccess(message: string): void {
    clearTimeout(this.successTimer);
    animateTo({ duration: 220, curve: Curve.EaseOut }, () => { this.successMessage = message; });
    this.successTimer = setTimeout(() => {
      animateTo({ duration: 180, curve: Curve.EaseIn }, () => { this.successMessage = ''; });
    }, 3000);
  }
  async execute(work: () => Promise<void>): Promise<void> {
    if (this.busy) { return; } this.busy = true; this.notice = '';
    try { await work(); } catch (error) { this.notice = (error as Error).message || '操作失败，请重试'; }
    finally { this.loggedIn = this.api.token.length > 0; if (!this.loggedIn && this.videoURL) { this.controller.close(); this.videoURL = ''; } this.busy = false; }
  }
  async authenticate(): Promise<void> {
    if (!/^\d{11}$/.test(this.mobile) || this.password.length < 6) { throw new Error('请输入11位手机号和至少6位密码'); }
    if ((this.authMode === 1 && !this.agreed) || (this.authMode !== 0 && !this.code)) { throw new Error('请同意隐私政策并输入验证码'); }
    if (this.authMode !== 0 && this.password !== this.repeatPassword) { throw new Error('两次密码输入不一致'); }
    if (this.authMode === 1 && !this.username.trim()) { throw new Error('请输入昵称'); }
    await this.api.saveURL(this.server);
    const body = new AuthBody(); body.mobile = await encrypt(this.mobile); body.password = await encrypt(this.password);
    if (this.authMode !== 0) { body.verificationCode = this.code; }
    if (this.authMode === 1) { body.username = this.username; body.roles = 'editor'; body.avatar = 'https://lemoncity.oss-cn-shanghai.aliyuncs.com/avatar/avater01.png'; }
    if (this.authMode === 0) {
      const token = await this.api.post<string>('user/login', body); if (!token || typeof token !== 'string') { throw new Error('登录未返回有效凭证'); }
      await this.api.saveToken(token); this.password = ''; this.loggedIn = true; this.page = 'home';
      this.user = await this.api.post<User>('user/info'); this.categories = await this.api.post<Category[]>('dict/selectByKind', new KindBody());
    } else { await this.api.post<Object>(this.authMode === 1 ? 'user/register' : 'user/change/password', body); this.authMode = 0; this.showSuccess('操作成功，请登录'); }
  }
  async openCatalog(code: string): Promise<void> {
    const body = new CategoryBody(); body.categoryNo = code; body.searchText = code ? '' : this.search.trim();
    this.courses = await this.api.post<Course[]>('category/selectByCategoryNo', body); this.page = 'catalog';
  }
  async openSeries(course: Course): Promise<void> {
    if (this.page === 'catalog' && this.user.vip === 0 && course.id !== 3) { this.page = 'profile'; return; }
    const body = new CategoryIDBody(); body.categoryId = course.id;
    this.episodes = await this.api.post<Course[]>('curriculum/selectByCategoryId', body); this.seriesReturn = this.page; this.seriesTitle = courseTitle(course); this.page = 'series';
  }
  async toggleEpisodeCollection(): Promise<void> {
    const course = this.detail;
    const user = this.user.userId;
    const body = new SpecializeBody();
    body.curriculumId = course.id;
    body.specialize = this.episodeCollected ? 1 : 0;
    await this.api.post<Object>('curriculumUserDaydayuse/specialize', body);
    this.episodeCollected = body.specialize === 0;
    const others = (this.study.curriculumList ?? []).filter((item: Course) => item.id !== course.id);
    this.study = {
      categoryList: this.study.categoryList,
      curriculumList: this.episodeCollected ? [course].concat(others) : others
    };
    await this.api.episodeMark(user, course.id, body.specialize);
    this.showSuccess(this.episodeCollected ? '已加入专注' : '已从专注移除');
  }
  async openPlayer(id: number): Promise<void> {
    const previous = this.page; this.abMode = false; this.videoURL = ''; this.playhead = 0; this.duration = 0; this.playing = false; this.active = -1; this.pendingA = -1; this.recordsReady = false; this.segments = [];
    const local = this.downloads.localPath(id);
    if (local) {
      const cached = this.downloaded.find((entry: DownloadEntry) => entry.id === id);
      this.detail = { id: id, curriculumName: cached?.name ?? '离线视频', categoryId: cached?.categoryId ?? 0 }; this.videoURL = local;
    } else {
      const body = new IDBody(); body.id = id; this.detail = await this.api.post<Course>('curriculum/load', body);
      this.videoURL = this.detail.url || this.detail.videoUrl || ''; if (!/^https?:\/\//.test(this.videoURL)) { throw new Error('视频地址无效'); }
    }
    let mark = await this.api.episodeMark(this.user.userId, id);
    try {
      const study = await this.api.post<Study>('study/list');
      if (Array.isArray(study.curriculumList)) {
        mark = study.curriculumList.some((item: Course) => item.id === id) ? 0 : 1;
        this.study = study;
        await this.api.episodeMark(this.user.userId, id, mark);
      }
    } catch (_) {
      // Keep the last confirmed mark when the study list is unavailable.
    }
    this.episodeCollected = mark === 0;
    this.playerReturn = previous; this.page = 'player';
    const body = new CurriculumIDBody(); body.curriculumId = id;
    const records = await this.api.post<Records>('curriculumUserRecord/pageList', body);
    this.segments = (records?.recordPhase ?? []).filter(validSegment).sort((a: Segment, b: Segment) => a.APos - b.APos); this.recordsReady = true;
  }
  seek(value: number): void { this.playhead = boundedSeek(value, this.duration); this.seekUntil = Date.now() + 500; this.controller.setCurrentTime(this.playhead); }
  recordA(): void { if (!this.playing) { this.notice = '请先播放'; return; } this.pendingA = this.pendingA < 0 ? this.playhead : -1; }
  recordB(): void {
    if (!this.playing) { this.notice = '请先播放'; return; }
    if (this.pendingA < 0 || this.playhead <= this.pendingA) { this.notice = '先设置A点，B点必须晚于A点'; return; }
    const selected = this.active >= 0 ? this.segments[this.active] : undefined;
    this.segments = this.segments.concat([{ APos: this.pendingA, BPos: this.playhead }]).sort((a: Segment, b: Segment) => a.APos - b.APos);
    this.active = selected ? this.segments.findIndex((s: Segment) => s.APos === selected.APos && s.BPos === selected.BPos) : -1; this.pendingA = -1;
  }
  select(index: number): void { this.active = toggleActive(this.active, index, this.segments.length); if (this.active >= 0) { this.seek(this.segments[this.active].APos); this.controller.start(); } }
  stepSegment(direction: number): void {
    let index = this.active + direction;
    if (this.active < 0) {
      if (direction > 0) {
        index = this.segments.findIndex((segment: Segment) => segment.APos >= this.playhead);
      } else {
        index = this.segments.length - 1;
        while (index >= 0 && this.segments[index].APos >= this.playhead) { index--; }
      }
    }
    if (index >= 0 && index < this.segments.length) { this.select(index); }
  }
  remove(index: number): void { this.segments = this.segments.filter((s: Segment, i: number) => i !== index); this.active = activeAfterDelete(this.active, index); }
  async saveRecords(): Promise<void> {
    if (!this.recordsReady) { throw new Error('请先成功加载云端记录'); }
    const body = new SaveRecordsBody(); body.curriculumId = this.detail.id; body.curriculumName = courseTitle(this.detail); body.category = this.detail.categoryId ?? 0; body.recordPhase = this.segments;
    await this.api.post<Object>('curriculumUserRecord/insertOrUpdate', body); this.showSuccess('AB记录已保存');
  }
  clear(): void { this.api.token = ''; this.loggedIn = false; this.user = { userId: 0, username: '', vip: 0 }; this.categories = []; this.courses = []; this.episodes = []; this.segments = []; this.study = {}; this.page = 'home'; }
  back(): void { if (this.page === 'player') { this.controller.close(); this.videoURL = ''; this.page = this.playerReturn; } else { this.page = this.page === 'series' ? this.seriesReturn : this.page === 'downloads' ? 'study' : 'home'; } }
  @Builder
  authView() {
    Column({ space: 16 }) {
      Image('https://lemoncity.oss-cn-shanghai.aliyuncs.com/logo/firefox_word.png').width(66).height(66).margin({ bottom: 24 })
      TextInput({ placeholder: '请输入手机号', text: this.mobile }).height(48).borderRadius(6).backgroundColor($r('app.color.field')).type(InputType.PhoneNumber).onChange((v: string) => { this.mobile = v; })
      if (this.authMode === 1) { TextInput({ placeholder: '请输入用户名', text: this.username }).height(48).borderRadius(6).onChange((v: string) => { this.username = v; }) }
      TextInput({ placeholder: '请输入密码', text: this.password }).height(48).borderRadius(6).backgroundColor($r('app.color.field')).type(InputType.Password).onChange((v: string) => { this.password = v; })
      if (this.authMode !== 0) {
        TextInput({ placeholder: '确认密码', text: this.repeatPassword }).height(48).borderRadius(6).type(InputType.Password).onChange((v: string) => { this.repeatPassword = v; })
        Row({ space: 8 }) {
          TextInput({ placeholder: '验证码', text: this.code }).layoutWeight(1).onChange((v: string) => { this.code = v; })
          Button(this.countdown > 0 ? this.countdown + '秒后重试' : '发送验证码', { type: ButtonType.Normal }).height(40).fontSize(14).padding({ left: 14, right: 14 }).enabled(this.countdown === 0).backgroundColor($r('app.color.accent_soft')).fontColor($r('app.color.accent_text')).borderRadius(10).onClick(() => { this.execute(async () => {
            if (!/^\d{11}$/.test(this.mobile)) { throw new Error('请输入11位手机号'); }
            const body = new MobileBody(); body.mobile = await encrypt(this.mobile);
            await this.api.post<Object>('user/sendCode', body);
            this.countdown = 60;
            this.countdownTimer = setInterval(() => { this.countdown--; if (this.countdown <= 0) { clearInterval(this.countdownTimer); } }, 1000);
            this.showSuccess('验证码已发送');
          }); })
        }
      }
      Button(this.authMode === 0 ? '登陆' : this.authMode === 1 ? '注册' : '修改密码').width('100%').height(48).borderRadius(4).backgroundColor('#258F85').margin({ top: 16 }).fontColor(Color.White).onClick(() => { this.execute(async () => { await this.authenticate(); }); })
      if (this.authMode === 0) {
        Text('立即注册').fontSize(14).fontColor($r('app.color.text_secondary')).margin({ top: 14 }).onClick(() => { this.privacyRegistration = true; this.showingPrivacy = true; })
        Text('忘记密码').fontSize(14).fontColor($r('app.color.text_secondary')).margin({ top: 14 }).onClick(() => { this.authMode = 2; })
      } else { Text('已有账号去登陆').fontSize(14).fontColor($r('app.color.text_secondary')).onClick(() => { this.authMode = 0; }) }
    }.padding({ left: 40, right: 40, top: 40, bottom: 40 }).width('100%').constraintSize({ minHeight: '90%' }).justifyContent(FlexAlign.Center)
  }

  categoryImage(name: string): Resource {
    switch (name.toLowerCase()) {
      case 'news': return $r('app.media.icon_news');
      case 'documentary': return $r('app.media.icon_documentary');
      case 'talkshow': return $r('app.media.icon_talkshow');
      case 'action': return $r('app.media.icon_action');
      case 'animation': return $r('app.media.icon_animation');
      case 'detective': return $r('app.media.icon_detective');
      case 'live': return $r('app.media.icon_live');
      case 'moive': return $r('app.media.icon_moive');
      case 'speech': return $r('app.media.icon_speech');
      case 'blog': return $r('app.media.icon_blog');
      default: return $r('app.media.icon_home');
    }
  }
  @Builder
  homeView() {
    Column({ space: 16 }) {
      Row({ space: 10 }) {
        TextInput({ placeholder: '搜索', text: this.search }).layoutWeight(1).height(44).borderRadius(16).backgroundColor($r('app.color.field')).onChange((v: string) => { this.search = v; })
        Text('搜索').fontSize(16).fontColor($r('app.color.accent')).onClick(() => { if (this.search.trim()) { this.execute(async () => { await this.openCatalog(''); }); } })
      }.padding({ left: 16, right: 16, top: 8 })
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Start }) {
        ForEach(this.categories, (category: Category) => {
          Column() {
            Column({ space: 6 }) {
              Image(this.categoryImage(category.img || '')).width(56).height(56).padding(13).backgroundColor($r('app.color.accent_soft')).borderRadius(16)
              Text(category.desc).fontSize(13).fontColor($r('app.color.text_primary'))
            }.width('100%').padding(8).onClick(() => { this.search = ''; this.execute(async () => { await this.openCatalog(category.code); }); })
          }
          .width('33.33%')
        })
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  catalogView() {
    Column({ space: 16 }) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Start }) {
      ForEach(this.courses, (course: Course, index: number) => {
        Column() {
        Column({ space: 6 }) {
          if (course.poster) { Image(course.poster).height(180).width('100%').objectFit(ImageFit.Contain).onClick(() => { this.execute(async () => { await this.openSeries(course); }); }) }
          Text(courseTitle(course) + (this.user.vip === 0 && course.id !== 3 ? ' 🔒' : '')).fontSize(14).fontColor($r('app.color.text_primary')).maxLines(2).onClick(() => { this.execute(async () => { await this.openSeries(course); }); })
          Row({ space: 16 }) {
            Text(course.thumbUp === 0 ? '♥ 已赞' : '♡ 赞').fontSize(13).fontColor($r('app.color.accent')).onClick(() => { this.execute(async () => {
              const body = new ThumbBody(); body.curriculumId = course.id; body.thumbUp = (course.thumbUp ?? 1) === 0 ? 1 : 0;
              await this.api.post<Object>('curriculumGoodUserRelated/thumbUp', body); const next = this.courses.slice(); next[index].thumbUp = body.thumbUp; this.courses = next;
            }); })
            Text(course.collection === 0 ? '★' : '☆').fontSize(20).fontColor($r('app.color.accent')).onClick(() => { this.execute(async () => {
              const body = new CollectionBody(); body.curriculumId = course.id; body.collection = (course.collection ?? 1) === 0 ? 1 : 0;
              await this.api.post<Object>('curriculumScheduleUserRelated/collection', body);
              const next = this.courses.slice();
              next[index].collection = body.collection;
              this.courses = next;
              const others = (this.study.categoryList ?? []).filter((item: Course) => item.id !== course.id);
              this.study = {
                curriculumList: this.study.curriculumList,
                categoryList: body.collection === 0 ? [course].concat(others) : others
              };
              this.showSuccess(body.collection === 0 ? '已加入专注' : '已从专注移除');
            }); })
          }
        }.width('100%').padding(6).backgroundColor($r('app.color.surface')).borderRadius(12)
        }.width('50%').padding(4)
      })
      }.width('100%')
    }.padding(16).width('100%')
  }
  @Builder
  seriesView() {
    Column({ space: 0 }) {
      ForEach(this.episodes, (episode: Course, index: number) => {
        Row({ space: 12 }) {
          if (episode.thumbnail) { Image(episode.thumbnail).width(56).height(56).objectFit(ImageFit.Contain) }
          Column({ space: 6 }) {
          Text(courseTitle(episode) + (this.user.vip === 0 && index >= 10 ? ' 🔒' : '')).fontSize(16).fontColor($r('app.color.accent')).width('100%').onClick(() => {
            if (this.user.vip === 0 && index >= 10) { this.page = 'profile'; } else { this.execute(async () => { await this.openPlayer(episode.id); }); }
          })
          Text(episode.curriculumDesc || episode.desc || '').fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(2)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.runningIDs.includes(episode.id)) {
            Column({ space: 4 }) {
              Progress({ value: this.downloadProgress[episode.id] ?? 0, total: 100, type: ProgressType.Linear }).width(72)
              Text((this.downloadProgress[episode.id] ?? 0) + '%').fontSize(12)
            }
            Button({ type: ButtonType.Normal }) {
              Image($r('app.media.download_cancel')).width(22).height(22)
            }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .accessibilityText('取消下载').onClick(() => { this.execute(async () => { await this.downloads.cancel(episode.id); }); })
          } else if (this.downloaded.some((entry: DownloadEntry) => entry.id === episode.id)) {
            Button({ type: ButtonType.Normal }) {
              Image($r('app.media.control_trash')).width(22).height(22)
            }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .accessibilityText('删除本地视频').onClick(() => {
                this.execute(async () => {
                  this.downloads.remove(episode.id);
                  this.showSuccess('本地视频已删除');
                });
              })
          } else {
            Button({ type: ButtonType.Normal }) {
              Image($r('app.media.download_start')).width(22).height(22)
            }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .accessibilityText('下载视频').onClick(() => { this.execute(async () => { await this.downloads.start(episode); }); })
          }
        }.width('100%').padding(16).backgroundColor($r('app.color.surface'))
        Divider().color($r('app.color.divider'))
      })
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  playerView() {
    Column({ space: 0 }) {
      Row() {
        this.backButton(() => { this.back(); })
      }.width('100%').justifyContent(FlexAlign.Start)
      if (this.videoURL) {
        XComponent({ id: 'listeningSurface', type: XComponentType.SURFACE, controller: this.surface })
          .width('100%').height(230).backgroundColor(Color.Black)
          .onLoad(() => {
            this.controller.open(getContext(this) as common.UIAbilityContext, this.videoURL,
              this.surface.getXComponentSurfaceId(), courseTitle(this.detail), this.detail.id);
          })
      }

      Row({ space: 4 }) {
        Text(this.clockTime(this.playhead)).fontSize(12).fontColor($r('app.color.text_muted')).width(40)
        Slider({ value: this.playhead, min: 0, max: Math.max(1, this.duration), step: 0.1 }).layoutWeight(1).selectedColor($r('app.color.accent')).onChange((value: number, mode: SliderChangeMode) => { if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) { this.seek(value); } })
        Text(this.clockTime(this.duration)).fontSize(12).fontColor($r('app.color.text_muted')).width(40)
      }.padding(8)
      Scroll() {
      Flex({ wrap: FlexWrap.Wrap }) {
        if (!this.segments.length) { Text('暂无记录').fontSize(12).fontColor($r('app.color.text_muted')).padding(8) }
        ForEach(this.segments, (segment: Segment, index: number) => {
          Column({ space: 2 }) {
            Image($r('app.media.control_heart')).width(24).height(24).fillColor(this.active === index ? $r('app.color.accent') : $r('app.color.heart_inactive'))
            Text((index + 1).toString()).fontSize(10).fontColor($r('app.color.text_muted'))
          }.padding(4).onClick(() => { this.select(index); }).gesture(LongPressGesture().onAction(() => {
            AlertDialog.show({ title: '确认删除', message: '确定要删除这条记录么？', primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '确定', action: () => { this.remove(index); } } });
          }))
        })
      }.width('100%').padding(8)

      }.layoutWeight(1).width('100%').align(Alignment.TopStart)
      Row() {
        if (!this.abMode) {
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_back5')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.seek(this.playhead - 5); })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_forward5')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.seek(this.playhead + 5); })
          Button({ type: ButtonType.Normal }) { Image(this.playing ? $r('app.media.control_pause') : $r('app.media.control_play')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { if (this.playing) { this.controller.pause(); } else { this.controller.start(); } })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_previous')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.stepSegment(-1); })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_next')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.stepSegment(1); })
          Button({ type: ButtonType.Normal }) {
            Image(this.episodeCollected ? $r('app.media.control_fire_collected') : $r('app.media.control_fire')).width(24).height(24)
          }.backgroundColor($r('app.color.surface')).layoutWeight(1).accessibilityText(this.episodeCollected ? '取消收藏' : '收藏')
            .onClick(() => { this.execute(async () => { await this.toggleEpisodeCollection(); }); })

          if (this.user.vip === 8) { Button({ type: ButtonType.Normal }) { Image($r('app.media.control_swap')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.abMode = true; }) }
        } else {
          Button('A', { type: ButtonType.Normal }).backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.recordA(); })
          Button('B', { type: ButtonType.Normal }).backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.recordB(); })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_back5')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.seek(this.playhead - 5); })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_forward5')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.seek(this.playhead + 5); })
          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_save')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.execute(async () => { await this.saveRecords(); }); })
      Button({ type: ButtonType.Normal }) { Image($r('app.media.control_trash')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).layoutWeight(1).onClick(() => { AlertDialog.show({ title: '清空记录', message: '确认删除云端AB记录？', primaryButton: { value: '取消', action: () => {} }, secondaryButton: { value: '确认删除', action: () => { this.execute(async () => {
        const body = new CurriculumIDBody(); body.curriculumId = this.detail.id; await this.api.post<Object>('curriculumUserRecord/deleteRecord', body); this.segments = []; this.active = -1; this.pendingA = -1; this.recordsReady = true;
      }); } } }); })

          Button({ type: ButtonType.Normal }) { Image($r('app.media.control_swap')).width(24).height(24) }.backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_muted')).fontSize(20).height(44).layoutWeight(1).onClick(() => { this.abMode = false; })
        }
      }.width('100%').padding(8)
    }.width('100%').height('100%')
  }
  clockTime(value: number): string { return Math.floor(value / 60) + ':' + Math.floor(value % 60).toString().padStart(2, '0'); }
  @Builder
  menuRow(label: string, action: () => void) {
    Row({ space: 12 }) {
      Text(label).fontSize(15).fontColor($r('app.color.text_primary')).layoutWeight(1)
      Text('›').fontSize(20).fontColor($r('app.color.text_muted'))
    }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 16, right: 16 }).onClick(action)
    Divider().color($r('app.color.divider'))
  }
  @Builder
  studyView() {
    Column({ space: 8 }) {
      Column({ space: 4 }) {
        Text('今天').fontSize(14).fontColor(Color.White)
        Text(new Date().toLocaleDateString('zh-CN')).fontSize(18).fontColor(Color.White).fontWeight(FontWeight.Bold)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(20).backgroundColor($r('app.color.hero')).borderRadius(12)
      if (this.study.categoryList?.length || this.study.curriculumList?.length) {
        Text('专注').fontWeight(FontWeight.Bold).fontSize(17)
      }
      if (this.study.categoryList?.length) {
        ForEach(this.study.categoryList, (course: Course) => {
          this.menuRow(courseTitle(course), () => { this.execute(async () => { await this.openSeries(course); }); })
        })
      }
      if (this.study.curriculumList?.length) {
        ForEach(this.study.curriculumList, (course: Course) => {
          this.menuRow(courseTitle(course), () => { this.execute(async () => { await this.openPlayer(course.id); }); })
        })
      }
      this.menuRow('离线视频', () => { this.page = 'downloads'; })
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
  }
  @Builder
  downloadsView() {
    Column({ space: 16 }) {
      if (this.progressLabel) { Text(this.progressLabel) }
      ForEach(this.runningIDs, (id: number) => {
        Progress({ value: this.downloadProgress[id] ?? 0, total: 100, type: ProgressType.Linear }).width('100%')
      })
      ForEach(this.runningIDs, (id: number) => { Button('视频 ' + id + ' 下载中，点击取消').backgroundColor($r('app.color.accent_soft')).fontColor($r('app.color.accent_text')).borderRadius(10).onClick(() => { this.execute(async () => { await this.downloads.cancel(id); }); }) })
      ForEach(this.downloaded, (entry: DownloadEntry) => {
        Row() { Button(entry.name).layoutWeight(1).backgroundColor($r('app.color.accent_soft')).fontColor($r('app.color.accent_text')).borderRadius(10).onClick(() => { this.execute(async () => { await this.openPlayer(entry.id); }); }); Button('删除本地视频').backgroundColor($r('app.color.accent_soft')).fontColor($r('app.color.accent_text')).borderRadius(10).onClick(() => { this.execute(async () => { this.downloads.remove(entry.id); }); }) }
      })
      if (!this.downloaded.length && !this.runningIDs.length) { Text('暂无下载，请在剧集列表中下载视频') }
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  profileView() {
    Column({ space: 0 }) {
      Row({ space: 16 }) {
        Image(this.user.avatar || 'https://lemoncity.oss-cn-shanghai.aliyuncs.com/avatar/avater01.png').width(60).height(60).borderRadius(30)
        Column({ space: 6 }) {
          Text(this.user.name || this.user.username || '我的账号').fontSize(16).fontWeight(FontWeight.Bold)
          Text(this.user.vip === 0 ? '普通用户' : 'VIP').fontSize(14).fontColor(this.user.vip === 0 ? $r('app.color.text_muted') : '#C4A25C')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.user.vip !== 0) { Text('VIP').fontWeight(FontWeight.Bold).fontColor('#C4A25C') }
      }.padding(16).width('100%')
      Row({ space: 12 }) {
        Text('夜间模式').fontSize(15).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .onClick(() => { this.changeTheme(!this.nightMode); })
        Toggle({ type: ToggleType.Switch, isOn: this.nightMode })
          .selectedColor($r('app.color.accent')).accessibilityText('夜间模式')
          .onChange((night: boolean) => { this.changeTheme(night); })
      }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 16, right: 16 })
      Divider().color($r('app.color.divider'))
      this.menuRow('建议', () => { this.suggestDialog.open(); })
      if (this.user.vip === 8) {
        this.menuRow('设置 VIP', () => { this.vipDialog.open(); })
      }
      this.menuRow('会员说明', () => { this.showingVIP = true; })
      this.menuRow('隐私政策', () => { this.privacyRegistration = false; this.showingPrivacy = true; })
      this.menuRow('登出', () => { this.confirmAccountAction(false); })
      this.menuRow('注销用户', () => { this.confirmAccountAction(true); })
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start)
  }
  changeTheme(night: boolean): void {
    if (this.nightMode !== night) {
      this.applyTheme(night);
      this.nightMode = night;
    }
  }
  confirmAccountAction(remove: boolean): void {
    const dialog = new CustomDialogController({
      alignment: DialogAlignment.Center,
      builder: AccountConfirmation({ remove: remove, confirm: () => {
        this.execute(async () => {
          if (remove) {
            const body = new RemoveBody();
            body.id = this.user.userId;
            await this.api.post<Object>('user/removal', body);
          } else {
            await this.api.post<Object>('user/logout');
          }
          await this.api.saveToken('');
          this.clear();
        });
      } })
    });
    dialog.open();
  }
  @Builder
  backButton(back: () => void) {
    Button({ type: ButtonType.Normal }) {
      Image($r('app.media.nav_back')).width(24).height(24)
    }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
      .accessibilityText('返回').onClick(back)
  }
  @Builder
  pageHeader(title: string, back: () => void) {
    Row({ space: 8 }) {
      this.backButton(back)
      Text(title).fontSize(18).fontWeight(FontWeight.Medium).maxLines(2).layoutWeight(1)
    }.width('100%').padding({ right: 16 }).enabled(!this.busy)
    Divider().color($r('app.color.divider'))
  }
  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
      if (this.showingPrivacy) {
        this.pageHeader('隐私政策', () => { this.showingPrivacy = false; })
        Scroll() { Text(privacyText).padding(24) }.layoutWeight(1)
        if (this.privacyRegistration) { Button('同意并注册').backgroundColor($r('app.color.accent_soft')).fontColor($r('app.color.accent_text')).borderRadius(10).onClick(() => { this.agreed = true; this.authMode = 1; this.showingPrivacy = false; this.privacyRegistration = false; }) }
      } else if (this.showingVIP) {
        this.pageHeader('会员说明', () => { this.showingVIP = false; })
        Scroll() { Column({ space: 24 }) { Text('支付宝二维码').fontSize(24); Image('https://lemoncity.oss-cn-shanghai.aliyuncs.com/zhifubao/zhifubao.png').width(250).height(250).objectFit(ImageFit.Contain); Text('请在支付备注里面填写用户名，一个工作日左右开通'); Text('听力年度VIP ¥88\n听力与单词年度双VIP ¥158') }.padding(24) }.layoutWeight(1)
      } else {
        if (this.notice) { Text(this.notice).fontColor($r('app.color.error_text')).padding(12).width('100%') }
        if (this.busy) { LoadingProgress().width(32).height(32) }
        if (this.loggedIn && ['catalog', 'series', 'downloads'].includes(this.page)) {
          this.pageHeader(this.page === 'series' ? this.seriesTitle : this.page === 'catalog' ? '课程' : '离线视频', () => { this.back(); })
        }
        if (this.loggedIn && this.page === 'player') {
          Column() { this.playerView() }.layoutWeight(1).width('100%')
        } else {
        Scroll() {
          Column() {
            if (!this.ready) { if (!this.busy) { Button('重试').onClick(() => { this.restoreSession(); }) } }
            else if (!this.loggedIn) { this.authView() }
            else if (this.page === 'home') { this.homeView() }
            else if (this.page === 'catalog') { this.catalogView() }
            else if (this.page === 'series') { this.seriesView() }
            else if (this.page === 'player') { this.playerView() }
            else if (this.page === 'study') { this.studyView() }
            else if (this.page === 'downloads') { this.downloadsView() }
            else { this.profileView() }
          }.width('100%').enabled(!this.busy)
        }.layoutWeight(1).width('100%').align(Alignment.TopStart)
        }
        if (this.loggedIn && ['home', 'study', 'profile'].includes(this.page)) {
          Row({ space: 4 }) {
            Column({ space: 2 }) {
              Image(this.page === 'home' ? $r('app.media.icon_home') : $r('app.media.icon_home_inactive')).width(23).height(23)
              Text('类目').fontSize(12).fontColor(this.page === 'home' ? $r('app.color.accent_text') : $r('app.color.text_secondary'))
            }.height(48).justifyContent(FlexAlign.Center).layoutWeight(1).onClick(() => { this.page = 'home'; })
            Column({ space: 2 }) {
              Image(this.page === 'study' ? $r('app.media.icon_blog') : $r('app.media.icon_blog_inactive')).width(23).height(23)
              Text('学习').fontSize(12).fontColor(this.page === 'study' ? $r('app.color.accent_text') : $r('app.color.text_secondary'))
            }.height(48).justifyContent(FlexAlign.Center).layoutWeight(1).onClick(() => { this.page = 'study'; this.execute(async () => { this.study = await this.api.post<Study>('study/list'); }); })

            Column({ space: 2 }) {
              Image(this.page === 'profile' ? $r('app.media.icon_profile') : $r('app.media.icon_profile_inactive')).width(23).height(23)
              Text('我的').fontSize(12).fontColor(this.page === 'profile' ? $r('app.color.accent_text') : $r('app.color.text_secondary'))
            }.height(48).justifyContent(FlexAlign.Center).layoutWeight(1).onClick(() => { this.page = 'profile'; this.execute(async () => { this.user = await this.api.post<User>('user/info'); }); })
          }.padding({ left: 8, right: 8, top: 4, bottom: 4 }).width('100%').backgroundColor($r('app.color.surface')).enabled(!this.busy)
        }
      }
      }.width('100%').height('100%').backgroundColor($r('app.color.surface'))
      if (this.successMessage) {
        Row({ space: 8 }) {
          Text('✓').fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.success_text'))
          Text(this.successMessage).fontSize(15).fontColor($r('app.color.success_text'))
        }.padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .backgroundColor($r('app.color.accent_soft')).borderRadius(20)
          .border({ width: 1, color: $r('app.color.success_border') }).margin({ top: 8 })
          .hitTestBehavior(HitTestMode.None)
          .transition(TransitionEffect.move(TransitionEdge.TOP).combine(TransitionEffect.OPACITY))
      }
    }.width('100%').height('100%')
  }
}
