import processing.serial.*;
import javax.sound.sampled.*;
import java.util.ArrayList;

String myComPort = "COM3"; 

Serial myPort;
float joyDX = 0;
float joyDY = 0;
boolean joyBtnTriggered = false;
int sysState = 0; // 0=正常遊戲, 3=管理者模式
int monsterSpeedLevel = 3;
int spawnDensity = 1;
boolean soundEnabled = true;
int adminCursor = 0;
String statusMsg = "";

// 玩家狀態與武器系統
float crosshairX, crosshairY;
int playerHP = 9;
int kills = 0;
int targetKills = 12;
int recoilShake = 0;
int muzzleFlash = 0;
int damageFlash = 0;
int jamTimer = 0;
int qteSuccessFlash = 0;
int scareTimer = 0;
int scareMemeType = 0; // 0=恐怖異形, 1=暗黑湯瑪士貼臉, 2=驚恐Doge貼臉
int lastScareKill = -1;

// 黃點 QTE 超載處決系統變數
boolean qteActive = false;
int qtePos = 0;
int qteDir = 1;
int qteTarget1 = 4;
int qteTarget2 = -1;
int lastQteMoveTime = 0;
HorrorEntity3D qteLockedMonster = null;

// 劇情與結束狀態
boolean showIntroStory = true;
int storyPage = 0;
int gameOutcome = 0; // 0=進行中, 1=成功逃脫, 2=陣亡

// 3D 實體與粒子清單
ArrayList<HorrorEntity3D> monsters = new ArrayList<HorrorEntity3D>();
ArrayList<BloodParticle3D> bloodParticles = new ArrayList<BloodParticle3D>();
ArrayList<BloodDecal2D> screenBloodSplats = new ArrayList<BloodDecal2D>();

PFont uiFont;
String radioDialogue = "通訊員 V-07：「3D 戰術頭盔已連線！搖桿瞄準，按【空白鍵】開火！小心走廊裡的異常個體！」";

// 16-bit 立體聲恐怖音效引擎
volatile boolean audioRunning = true;
volatile int gunSoundTrigger = 0;
volatile int hitSoundTrigger = 0; // 1=受傷, 2=恐怖尖嘯, 3=卡彈, 4=土撥鼠魔性尖叫, 5=湯瑪士汽笛
int bgmStep = 0;
double[] darkDroneFreqs = {55.0, 58.27, 51.91, 49.00, 61.74, 55.0, 46.25, 51.91};

void setup() {
  fullScreen(P3D);
  smooth(8);

  uiFont = createFont("Microsoft JhengHei Bold", 24);
  textFont(uiFont);

  crosshairX = width / 2.0;
  crosshairY = height / 2.0;

  startRealisticHorrorAudio();

  try {
    myPort = new Serial(this, myComPort, 9600);
    myPort.bufferUntil('\n');
    statusMsg = "3D 神經瞄準終端已連線 // 埠號: " + myComPort;
  } catch (Exception e) {
    statusMsg = "未偵測到硬體 (" + myComPort + ") // 滑鼠移動瞄準 ＋【空白鍵】射擊";
    println(e.getMessage());
  }

  spawnMonsterWave();
}

void draw() {
  if (showIntroStory) {
    draw2DIntroScreen();
    return;
  }

  if (sysState == 3) {
    draw2DAdminOverlay();
    return;
  }

  if (gameOutcome != 0) {
    draw2DEndingScreen();
    return;
  }

  // 每擊殺 4 隻觸發貼臉驚嚇（50% 機率為迷因大臉彩蛋！）
  if (kills > 0 && kills % 4 == 0 && kills != lastScareKill) {
    scareTimer = 60;
    lastScareKill = kills;
    scareMemeType = (random(1) < 0.55) ? int(random(1, 3)) : 0;
    hitSoundTrigger = (scareMemeType == 1) ? 5 : 2;
  }

  if (scareTimer > 0) {
    scareTimer--;
    draw3DJumpScare();
    return;
  }

  if (jamTimer > 0) jamTimer--;
  if (qteSuccessFlash > 0) qteSuccessFlash--;

  updateAiming();
  updateQTE();

  // =====================================================================
  // ★ 第一階段：3D 空間場景、3D 光照、3D 異形/迷因彩蛋與 3D 武器渲染 ★
  // =====================================================================
  background(6, 8, 12);
  hint(ENABLE_DEPTH_TEST);

  float shakeX = (recoilShake > 0) ? random(-recoilShake * 1.4, recoilShake * 1.4) : 0;
  float shakeY = (recoilShake > 0) ? random(-recoilShake * 1.4, recoilShake * 1.4) : 0;
  if (damageFlash > 0) {
    shakeX += random(-18, 18);
    shakeY += random(-14, 14);
    damageFlash--;
  }
  if (recoilShake > 0) recoilShake--;

  camera(width/2.0 + shakeX, height/2.0 + shakeY, (height/2.0) / tan(PI*30.0 / 180.0),
         width/2.0, height/2.0, 0,
         0, 1, 0);

  ambientLight(36, 42, 52);
  float alarmPulse = (sin(frameCount * 0.12) + 1.0) * 0.5;
  pointLight(190 * alarmPulse + 40, 15, 25, width/2.0, height * 0.25, -1600);
  pointLight(35, 110, 165, width/2.0, height * 0.22, -650);

  float aimDirX = (crosshairX - width/2.0) * 1.4;
  float aimDirY = (crosshairY - height/2.0) * 1.4;
  spotLight(235, 242, 255, width/2.0, height/2.0, 420, aimDirX, aimDirY, -1000, PI/4.5, 18);

  if (muzzleFlash > 0) {
    pointLight(255, 210, 110, width * 0.65, height * 0.7, 250);
  }

  draw3DCorridorEnvironment();

  for (int i = monsters.size() - 1; i >= 0; i--) {
    HorrorEntity3D m = monsters.get(i);
    m.update(qteActive ? 0.42 : 1.0);
    m.display();

    if (m.z >= 190) {
      if (qteLockedMonster == m) {
        qteActive = false;
        qteLockedMonster = null;
      }
      int dmg = (m.type == 2 || m.type == 5) ? 3 : 2;
      monsters.remove(i);
      playerHP = max(0, playerHP - dmg);
      damageFlash = 24;
      hitSoundTrigger = (m.type == 3) ? 5 : ((m.type == 5) ? 4 : 1);
      radioDialogue = "通訊員 V-07：「警告！被【" + m.typeName + "】撞飛了！裝甲受損 -" + dmg + "！」";
      if (myPort != null) {
        myPort.write('H');
        myPort.write(str(playerHP));
      }
      if (playerHP <= 0) {
        gameOutcome = 2;
      } else {
        spawnMonsterWave();
      }
    }
  }

  if (monsters.size() < spawnDensity && gameOutcome == 0) {
    spawnMonsterWave();
  }

  updateAndDraw3DBlood();
  draw3DWeaponAndLaser();

  // =====================================================================
  // ★ 第二階段：2D 抬頭顯示器（HUD、QTE 軌道、暗角） ★
  // =====================================================================
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();

  for (int i = screenBloodSplats.size() - 1; i >= 0; i--) {
    BloodDecal2D bd = screenBloodSplats.get(i);
    bd.display();
    if (bd.alpha <= 0) screenBloodSplats.remove(i);
  }

  if (qteSuccessFlash > 0) {
    fill(255, 220, 60, qteSuccessFlash * 6);
    noStroke();
    rect(0, 0, width, height);
  }
  if (damageFlash > 0) {
    fill(185, 0, 12, damageFlash * 7);
    noStroke();
    rect(0, 0, width, height);
  }

  drawCinematicVignette();
  draw2DCrosshair();
  drawTacticalHelmetHUD();

  if (qteActive) {
    drawQTEOverlay();
  }
}

void draw3DCorridorEnvironment() {
  float hallW = 920;
  float hallH = 620;
  float startZ = 400;
  float endZ = -2800;
  float cx = width / 2.0;
  float cy = height / 2.0;

  noStroke();
  fill(22, 26, 32);
  beginShape();
  vertex(cx - hallW/2, cy + hallH/2, startZ);
  vertex(cx + hallW/2, cy + hallH/2, startZ);
  vertex(cx + hallW/2, cy + hallH/2, endZ);
  vertex(cx - hallW/2, cy + hallH/2, endZ);
  endShape(CLOSE);

  fill(14, 17, 22);
  beginShape();
  vertex(cx - hallW/2, cy - hallH/2, startZ);
  vertex(cx + hallW/2, cy - hallH/2, startZ);
  vertex(cx + hallW/2, cy - hallH/2, endZ);
  vertex(cx - hallW/2, cy - hallH/2, endZ);
  endShape(CLOSE);

  fill(26, 30, 38);
  beginShape();
  vertex(cx - hallW/2, cy - hallH/2, startZ);
  vertex(cx - hallW/2, cy + hallH/2, startZ);
  vertex(cx - hallW/2, cy + hallH/2, endZ);
  vertex(cx - hallW/2, cy - hallH/2, endZ);
  endShape(CLOSE);

  fill(26, 30, 38);
  beginShape();
  vertex(cx + hallW/2, cy - hallH/2, startZ);
  vertex(cx + hallW/2, cy + hallH/2, startZ);
  vertex(cx + hallW/2, cy + hallH/2, endZ);
  vertex(cx + hallW/2, cy - hallH/2, endZ);
  endShape(CLOSE);

  fill(4, 5, 8);
  beginShape();
  vertex(cx - hallW/2, cy - hallH/2, endZ);
  vertex(cx + hallW/2, cy - hallH/2, endZ);
  vertex(cx + hallW/2, cy + hallH/2, endZ);
  vertex(cx - hallW/2, cy + hallH/2, endZ);
  endShape(CLOSE);

  for (float z = 100; z > endZ; z -= 320) {
    pushMatrix();
    translate(cx - hallW/2 + 25, cy, z);
    fill(38, 44, 54);
    box(50, hallH, 42);
    popMatrix();

    pushMatrix();
    translate(cx + hallW/2 - 25, cy, z);
    fill(38, 44, 54);
    box(50, hallH, 42);
    popMatrix();

    pushMatrix();
    translate(cx, cy - hallH/2 + 22, z);
    fill(32, 37, 46);
    box(hallW, 44, 42);
    popMatrix();

    pushMatrix();
    translate(cx, cy - hallH/2 + 48, z);
    emissive(z % 640 == 0 ? color(180, 20, 30) : color(30, 140, 190));
    fill(255);
    box(240, 8, 14);
    emissive(0);
    popMatrix();

    pushMatrix();
    translate(cx, cy + hallH/2 - 2, z);
    emissive(color(0, 110, 140));
    fill(0, 180, 220);
    box(16, 4, 140);
    emissive(0);
    popMatrix();
  }
}

void draw3DWeaponAndLaser() {
  float gunX = width * 0.68 + (crosshairX - width/2.0) * 0.14;
  float gunY = height * 0.84 + (crosshairY - height/2.0) * 0.10 + recoilShake * 2.5;
  float gunZ = 330;

  float yaw = atan2(crosshairX - gunX, -650);
  float pitch = atan2(crosshairY - gunY, -650);

  pushMatrix();
  translate(gunX, gunY, gunZ);
  rotateY(-yaw * 0.85);
  rotateX(pitch * 0.85);

  noStroke();
  fill(35, 40, 48);
  box(34, 44, 240);

  translate(0, -14, -110);
  fill(55, 62, 72);
  box(20, 20, 160);

  translate(0, -12, 20);
  emissive(jamTimer > 0 ? color(220, 80, 10) : color(0, 190, 235));
  fill(180, 245, 255);
  box(10, 8, 120);
  emissive(0);

  if (muzzleFlash > 0) {
    muzzleFlash--;
    translate(0, 12, -110);
    emissive(qteSuccessFlash > 0 ? color(255, 220, 80) : color(255, 160, 40));
    fill(255, 240, 180, 220);
    sphere(random(28, 46));
    emissive(0);
  }
  popMatrix();

  stroke(jamTimer > 0 ? color(255, 150, 0, 170) : color(255, 25, 35, 180));
  strokeWeight(2.5);
  float targetWorldX = width/2.0 + (crosshairX - width/2.0) * 1.4;
  float targetWorldY = height/2.0 + (crosshairY - height/2.0) * 1.4;
  line(gunX - 10, gunY - 18, gunZ - 140, targetWorldX, targetWorldY, -600);
}

// =========================================================================
// ★ 3D 立體怪物類別（3 種恐怖異形 ＋ 3 種經典迷因人物彩蛋） ★
// =========================================================================
class HorrorEntity3D {
  float x, y, z;
  // 0=潛行爬行者, 1=巨顎重甲獸, 2=自爆寄生體
  // 3=【彩蛋】暗黑湯瑪士小火車, 4=【彩蛋】黑人問號 ???, 5=【彩蛋】慘叫土撥鼠
  int type;
  String typeName;
  boolean isMeme;
  int hp, maxHp;
  float sizeMult;
  float walkPhase;
  float screenHeadX, screenHeadY;
  float screenBodyX, screenBodyY;
  float apparentScale = 0.2;

  HorrorEntity3D(float startX, float startY, int type) {
    this.x = startX;
    this.y = startY;
    this.z = -2400;
    this.type = type;
    this.isMeme = (type >= 3);
    this.walkPhase = random(TWO_PI);

    if (type == 0) {
      this.typeName = "潛行爬行者";
      this.maxHp = 3;
      this.sizeMult = 1.0;
    } else if (type == 1) {
      this.typeName = "巨顎重甲獸";
      this.maxHp = 6;
      this.sizeMult = 1.32;
    } else if (type == 2) {
      this.typeName = "自爆寄生體";
      this.maxHp = 2;
      this.sizeMult = 0.92;
    } else if (type == 3) {
      this.typeName = "【迷因彩蛋】暗黑湯瑪士";
      this.maxHp = 5;
      this.sizeMult = 1.25;
    } else if (type == 4) {
      this.typeName = "【迷因彩蛋】黑人問號 ???";
      this.maxHp = 3;
      this.sizeMult = 1.05;
    } else {
      this.typeName = "【迷因彩蛋】慘叫土撥鼠";
      this.maxHp = 2;
      this.sizeMult = 0.95;
    }
    this.hp = this.maxHp;
  }

  void update(float timeScale) {
    float baseZSpeed = map(monsterSpeedLevel, 1, 10, 5.5, 17.5);
    float typeMult = (type == 2 || type == 5) ? 1.42 : ((type == 1 || type == 3) ? 0.82 : 1.0);
    z += baseZSpeed * typeMult * timeScale;

    walkPhase += (type == 2 || type == 5 ? 0.26 : 0.15) * timeScale;
    float swayAmp = (type == 3) ? 1.2 : ((type == 1) ? 2.5 : (type == 2 ? 6.5 : 4.5));
    x += sin(walkPhase) * swayAmp * timeScale;
    x = constrain(x, width/2.0 - 300, width/2.0 + 300);

    float floorY = height/2.0 + 185;
    y = floorY - abs(sin(walkPhase)) * (type == 3 ? 6 : 22);
  }

  void display() {
    pushMatrix();
    translate(x, y, z);
    scale(sizeMult);

    screenBodyX = screenX(0, -35, 0);
    screenBodyY = screenY(0, -35, 0);
    screenHeadX = screenX(0, -110, 40);
    screenHeadY = screenY(0, -110, 40);
    float edgeX = screenX(85, -30, 0);
    apparentScale = max(0.15, abs(edgeX - screenBodyX) / 85.0);

    if (qteLockedMonster == this) {
      pushMatrix();
      translate(0, -45, 0);
      rotateY(frameCount * 0.08);
      noFill();
      stroke(255, 215, 45);
      strokeWeight(4);
      ellipse(0, 0, 230, 230);
      popMatrix();
    }

    noStroke();
    if (type == 0) draw3DStalker();
    else if (type == 1) draw3DBrute();
    else if (type == 2) draw3DBanshee();
    else if (type == 3) draw3DThomasMeme();
    else if (type == 4) draw3DNickYoungMeme();
    else draw3DMarmotMeme();

    popMatrix();
  }

  // --- 原有 3 種恐怖異形模型 ---
  void draw3DStalker() {
    pushMatrix();
    translate(0, -35, 0);
    rotateX(0.35);
    fill(42, 26, 34);
    sphere(58);
    popMatrix();

    for (int side = -1; side <= 1; side += 2) {
      for (int limb = 0; limb < 2; limb++) {
        pushMatrix();
        translate(side * 45, -20 + limb * 25, limb * 20 - 10);
        rotateZ(side * (0.6 + sin(walkPhase + limb) * 0.25));
        rotateY(cos(walkPhase + limb) * 0.3);
        fill(28, 20, 24);
        translate(side * 55, 20, 0);
        box(110, 14, 14);
        translate(side * 55, 35, 10);
        rotateZ(side * 0.8);
        fill(140, 130, 125);
        box(75, 8, 8);
        popMatrix();
      }
    }

    pushMatrix();
    translate(0, -110, 35);
    rotateY(sin(walkPhase * 0.6) * 0.2);
    fill(52, 42, 48);
    scale(0.85, 1.15, 1.35);
    sphere(44);

    emissive(color(240, 15, 25));
    fill(255, 40, 50);
    pushMatrix(); translate(-18, -8, 34); sphere(6); popMatrix();
    pushMatrix(); translate(18, -8, 34); sphere(6); popMatrix();
    emissive(0);

    translate(0, 22, 28);
    fill(15, 4, 6);
    box(32, 22, 26);
    fill(230, 225, 210);
    for (int tx = -12; tx <= 12; tx += 8) {
      pushMatrix(); translate(tx, -8, 12); box(3, 9, 3); popMatrix();
      pushMatrix(); translate(tx, 8, 12); box(3, 9, 3); popMatrix();
    }
    popMatrix();
  }

  void draw3DBrute() {
    pushMatrix();
    translate(0, -45, 0);
    fill(78, 32, 28);
    box(155, 145, 125);
    fill(145, 130, 118);
    pushMatrix(); translate(-88, -65, 10); rotateZ(-0.4); box(45, 70, 55); popMatrix();
    pushMatrix(); translate(88, -65, 10); rotateZ(0.4); box(45, 70, 55); popMatrix();
    popMatrix();

    pushMatrix();
    translate(0, -115, 55);
    fill(54, 24, 24);
    box(95, 82, 85);

    emissive(color(255, 30, 25));
    fill(255, 60, 50);
    for (int side = -1; side <= 1; side += 2) {
      pushMatrix(); translate(side * 28, -14, 44); sphere(6); popMatrix();
      pushMatrix(); translate(side * 16, -22, 44); sphere(5); popMatrix();
      pushMatrix(); translate(side * 22, 0, 44); sphere(5); popMatrix();
    }
    emissive(0);

    float jawOpen = abs(sin(walkPhase)) * 0.25;
    fill(175, 160, 145);
    pushMatrix(); translate(-34, 25, 45); rotateY(-jawOpen); box(18, 22, 65); popMatrix();
    pushMatrix(); translate(34, 25, 45); rotateY(jawOpen); box(18, 22, 65); popMatrix();
    popMatrix();
  }

  void draw3DBanshee() {
    float pulse = sin(frameCount * 0.28) * 8;
    pushMatrix();
    translate(0, -45, 0);
    emissive(color(70, 165, 20));
    fill(145, 235, 65, 210);
    sphere(62 + pulse);
    emissive(0);
    popMatrix();

    pushMatrix();
    translate(0, -112, 32);
    fill(175, 180, 165);
    sphere(36);
    translate(0, 6, 30);
    fill(15, 20, 12);
    sphere(18);
    popMatrix();
  }

  // =====================================================================
  // ★ 【迷因彩蛋 1】暗黑湯瑪士小火車 (Thomas the Dark Engine) ★
  // =====================================================================
  void draw3DThomasMeme() {
    // 藍色火車鍋爐主體與紅色車身底盤
    pushMatrix();
    translate(0, -55, -20);
    fill(25, 85, 165);
    box(118, 108, 190);
    // 紅色緩衝底盤
    translate(0, 58, 10);
    fill(185, 25, 30);
    box(132, 22, 210);
    popMatrix();

    // 駕駛室與煙囪
    pushMatrix();
    translate(0, -125, -60);
    fill(20, 70, 145);
    box(115, 65, 80);
    translate(0, -15, 95);
    fill(15, 18, 22);
    box(26, 48, 26); // 煙囪
    popMatrix();

    // 標誌性慘白圓臉與發光詭異紅眼＋僵硬微笑
    pushMatrix();
    translate(0, -68, 82);
    fill(215, 215, 210);
    sphere(54);

    // 詭異直視前方的紅光眼珠
    emissive(color(240, 20, 25));
    fill(255, 30, 30);
    pushMatrix(); translate(-18, -12, 46); sphere(9); popMatrix();
    pushMatrix(); translate(18, -12, 46); sphere(9); popMatrix();
    emissive(0);

    // 黑眼圈與鼻樑
    fill(20, 20, 22);
    pushMatrix(); translate(-18, -22, 45); box(22, 4, 6); popMatrix();
    pushMatrix(); translate(18, -22, 45); box(22, 4, 6); popMatrix();
    fill(185, 185, 180);
    pushMatrix(); translate(0, 2, 50); box(10, 16, 12); popMatrix();

    // 詭異大微笑嘴型
    fill(25, 15, 18);
    pushMatrix(); translate(0, 22, 46); box(42, 8, 8); popMatrix();
    pushMatrix(); translate(-22, 16, 44); rotateZ(0.5); box(12, 6, 8); popMatrix();
    pushMatrix(); translate(22, 16, 44); rotateZ(-0.5); box(12, 6, 8); popMatrix();
    popMatrix();
  }

  // =====================================================================
  // ★ 【迷因彩蛋 2】黑人問號 (Confused Nick Young ???) ★
  // =====================================================================
  void draw3DNickYoungMeme() {
    // 白色 T 恤軀幹與歪頭動作
    pushMatrix();
    translate(0, -35, 0);
    fill(230, 230, 230);
    box(92, 115, 52);
    // 攤開的雙手
    pushMatrix(); translate(-65, 10, 25); rotateZ(-0.4); fill(125, 82, 55); box(24, 75, 24); popMatrix();
    pushMatrix(); translate(65, 10, 25); rotateZ(0.4); fill(125, 82, 55); box(24, 75, 24); popMatrix();
    popMatrix();

    // 經典爆炸頭與困惑歪頭臉部
    pushMatrix();
    translate(0, -115, 15);
    rotateZ(0.18 + sin(walkPhase) * 0.08); // 經典歪頭殺

    // 蓬鬆爆炸捲髮
    fill(22, 18, 16);
    translate(0, -14, -6);
    sphere(54);

    // 臉部與八字困惑眉毛＋歪嘴微笑
    translate(0, 14, 14);
    fill(125, 82, 55);
    sphere(40);

    // 困惑皺眉眼睛
    fill(255);
    pushMatrix(); translate(-14, -6, 35); box(14, 7, 5); popMatrix();
    pushMatrix(); translate(14, -6, 35); box(14, 7, 5); popMatrix();
    fill(15);
    pushMatrix(); translate(-12, -6, 37); sphere(3.5); popMatrix();
    pushMatrix(); translate(16, -6, 37); sphere(3.5); popMatrix();
    // 八字眉
    pushMatrix(); translate(-14, -14, 36); rotateZ(-0.3); box(16, 4, 5); popMatrix();
    pushMatrix(); translate(14, -14, 36); rotateZ(0.3); box(16, 4, 5); popMatrix();
    // 困惑歪嘴
    fill(240);
    pushMatrix(); translate(4, 14, 36); rotateZ(-0.15); box(22, 6, 5); popMatrix();

    // 頭頂漂浮的三個立體問號「？？？？」
    translate(0, -68 + sin(frameCount * 0.15) * 6, 0);
    emissive(color(240, 240, 240));
    fill(255);
    textAlign(CENTER);
    textSize(42);
    text("?  ?  ?", 0, 0);
    emissive(0);
    popMatrix();
  }

  // =====================================================================
  // ★ 【迷因彩蛋 3】慘叫土撥鼠 (Screaming Marmot) ★
  // =====================================================================
  void draw3DMarmotMeme() {
    float vibrate = sin(frameCount * 0.8) * 3;
    pushMatrix();
    translate(vibrate, -45, 0);
    // 圓滾滾毛茸茸棕色身體
    fill(135, 95, 58);
    scale(1.05, 1.25, 0.95);
    sphere(56);
    // 淺色肚皮
    translate(0, 8, 22);
    fill(185, 150, 108);
    sphere(42);
    popMatrix();

    // 雙手舉起驚呼短爪
    fill(110, 75, 45);
    pushMatrix(); translate(-52, -45, 32); box(24, 16, 28); popMatrix();
    pushMatrix(); translate(52, -45, 32); box(24, 16, 28); popMatrix();

    // 土撥鼠大頭＋驚恐大眼＋經典「O」字型張嘴尖叫＋兩顆門牙
    pushMatrix();
    translate(vibrate, -112, 24);
    fill(145, 102, 62);
    sphere(44);

    // 圓圓小耳朵
    pushMatrix(); translate(-32, -26, 0); sphere(12); popMatrix();
    pushMatrix(); translate(32, -26, 0); sphere(12); popMatrix();

    // 瞪大圓眼
    fill(15);
    pushMatrix(); translate(-18, -10, 38); sphere(7); popMatrix();
    pushMatrix(); translate(18, -10, 38); sphere(7); popMatrix();
    fill(255);
    pushMatrix(); translate(-16, -12, 43); sphere(2.5); popMatrix();
    pushMatrix(); translate(20, -12, 43); sphere(2.5); popMatrix();

    // 經典 O 型尖叫大嘴＋大門牙
    fill(45, 12, 16);
    pushMatrix(); translate(0, 14, 38); sphere(16); popMatrix();
    fill(250, 248, 235);
    pushMatrix(); translate(-4, 3, 49); box(6, 9, 4); popMatrix();
    pushMatrix(); translate(4, 3, 49); box(6, 9, 4); popMatrix();
    popMatrix();
  }
}

// =========================================================================
// ★ 3D 血液噴濺粒子與 2D 面罩血漬 ★
// =========================================================================
class BloodParticle3D {
  float x, y, z, vx, vy, vz, size, life;
  BloodParticle3D(float x, float y, float z) {
    this.x = x;
    this.y = y;
    this.z = z;
    this.vx = random(-12, 12);
    this.vy = random(-14, 6);
    this.vz = random(-12, 12);
    this.size = random(5, 13);
    this.life = 255;
  }
  void update() {
    x += vx;
    y += vy;
    z += vz;
    vy += 0.65;
    life -= 12;
  }
  void display() {
    pushMatrix();
    translate(x, y, z);
    noStroke();
    emissive(color(110, 0, 8));
    fill(185, 10, 20, life);
    sphere(size);
    emissive(0);
    popMatrix();
  }
}

class BloodDecal2D {
  float x, y, r, alpha;
  BloodDecal2D(float x, float y) {
    this.x = x;
    this.y = y;
    this.r = random(55, 125);
    this.alpha = 175;
  }
  void display() {
    if (alpha <= 0) return;
    noStroke();
    fill(145, 5, 14, alpha);
    ellipse(x, y, r, r * 0.85);
    ellipse(x + r*0.3, y + r*0.2, r*0.5, r*0.6);
    alpha -= 0.35;
  }
}

void spawn3DBloodBurst(float x, float y, float z, int count) {
  for (int i = 0; i < count; i++) {
    bloodParticles.add(new BloodParticle3D(x, y, z));
  }
}

void updateAndDraw3DBlood() {
  for (int i = bloodParticles.size() - 1; i >= 0; i--) {
    BloodParticle3D bp = bloodParticles.get(i);
    bp.update();
    bp.display();
    if (bp.life <= 0) bloodParticles.remove(i);
  }
}

// =========================================================================
// ★ 搖桿瞄準 ＋ 空白鍵（SPACE）射擊與 3D 投影命中判定 ★
// =========================================================================
void updateAiming() {
  if (abs(joyDX) > 0 || abs(joyDY) > 0) {
    float sensitivity = 0.055;
    crosshairX += joyDX * sensitivity;
    crosshairY += joyDY * sensitivity;
  } else if (myPort == null) {
    crosshairX = mouseX;
    crosshairY = mouseY;
  }

  crosshairX = constrain(crosshairX, 60, width - 60);
  crosshairY = constrain(crosshairY, 60, height - 130);

  if (joyBtnTriggered) {
    handleActionInput();
    joyBtnTriggered = false;
  }
}

void keyPressed() {
  if (showIntroStory) {
    if (key == ' ' || keyCode == ENTER || keyCode == RETURN) {
      storyPage++;
      if (storyPage > 2) showIntroStory = false;
    }
    return;
  }

  if (gameOutcome != 0) {
    if (key == ' ' || key == 'r' || key == 'R') {
      resetFullGame();
    }
    return;
  }

  if (key == ' ') {
    handleActionInput();
  }
}

void mousePressed() {
  if (showIntroStory) {
    storyPage++;
    if (storyPage > 2) showIntroStory = false;
  } else if (gameOutcome != 0) {
    resetFullGame();
  }
}

void handleActionInput() {
  if (qteActive) {
    resolveQTE();
    return;
  }
  if (jamTimer > 0) {
    hitSoundTrigger = 3;
    return;
  }
  fireWeapon();
}

void fireWeapon() {
  recoilShake = 8;
  muzzleFlash = 4;
  gunSoundTrigger = 1;

  HorrorEntity3D closestHit = null;
  boolean hitHead = false;
  float bestZ = -99999;

  for (int i = 0; i < monsters.size(); i++) {
    HorrorEntity3D m = monsters.get(i);
    float headRadius = 56 * m.apparentScale * m.sizeMult;
    float bodyRadius = 96 * m.apparentScale * m.sizeMult;

    float dHead = dist(crosshairX, crosshairY, m.screenHeadX, m.screenHeadY);
    float dBody = dist(crosshairX, crosshairY, m.screenBodyX, m.screenBodyY);

    if ((dHead <= headRadius || dBody <= bodyRadius) && m.z > bestZ) {
      bestZ = m.z;
      closestHit = m;
      hitHead = (dHead <= headRadius);
    }
  }

  if (closestHit != null) {
    int dmg = hitHead ? 2 : 1;
    closestHit.hp -= dmg;
    closestHit.z = max(-2200, closestHit.z - (hitHead ? 260 : 140));
    spawn3DBloodBurst(closestHit.x, closestHit.y - (hitHead ? 110 : 40), closestHit.z, hitHead ? 28 : 16);

    // 如果打中迷因彩蛋，播放專屬魔性音效
    if (closestHit.type == 3) hitSoundTrigger = 5;
    if (closestHit.type == 5) hitSoundTrigger = 4;

    if (closestHit.hp <= 0) {
      killMonster(closestHit);
    } else {
      if (!qteActive && (closestHit.type == 1 || closestHit.type == 3 || random(1) < 0.42)) {
        triggerQTE(closestHit);
      } else {
        if (closestHit.type == 4) {
          radioDialogue = "通訊員 V-07：「什麼鬼？！這隻【黑人問號 ???】一臉困惑地朝你衝過來了！」";
        } else if (closestHit.type == 3) {
          radioDialogue = "通訊員 V-07：「嗚嗚——！！暗黑湯瑪士小火車鳴笛衝撞過來了，快觸發 QTE 攔停它！」";
        } else if (closestHit.type == 5) {
          radioDialogue = "通訊員 V-07：「啊啊啊啊啊——！！那隻土撥鼠叫得比警報器還大聲，快解決它！」";
        } else {
          radioDialogue = hitHead
            ? "通訊員 V-07：「3D 爆頭暴擊【" + closestHit.typeName + "】！繼續按空白鍵補槍！」"
            : "通訊員 V-07：「擊中軀幹！瞄準頭部弱點或等待黃點 QTE 處決！」";
        }
      }
    }
  }
}

void killMonster(HorrorEntity3D m) {
  spawn3DBloodBurst(m.x, m.y - 50, m.z, 45);
  if (m.z > -450) {
    screenBloodSplats.add(new BloodDecal2D(random(width*0.15, width*0.85), random(height*0.15, height*0.85)));
  }
  if (qteLockedMonster == m) {
    qteActive = false;
    qteLockedMonster = null;
  }
  monsters.remove(m);
  kills++;
  if (myPort != null) myPort.write('K');

  if (kills >= targetKills) {
    gameOutcome = 1;
  } else {
    radioDialogue = "通訊員 V-07：「消滅【" + m.typeName + "】！逃生艙充能 " + int((kills / (float)targetKills) * 100) + "%！」";
  }
}

void triggerQTE(HorrorEntity3D target) {
  qteActive = true;
  qteLockedMonster = target;
  qtePos = 0;
  qteDir = 1;
  lastQteMoveTime = millis();

  qteTarget1 = int(random(2, 7));
  qteTarget2 = (target.type == 1 || target.type == 3) ? ((qteTarget1 + 3) % 9) : -1;
  radioDialogue = "【QTE 弱點暴露】盯緊下方光點！重疊【黃色節點】時按下【空白鍵】一擊處決！";
}

void updateQTE() {
  if (!qteActive) return;
  if (qteLockedMonster == null || !monsters.contains(qteLockedMonster)) {
    qteActive = false;
    return;
  }

  int interval = constrain(135 - monsterSpeedLevel * 7, 65, 135);
  if (millis() - lastQteMoveTime >= interval) {
    lastQteMoveTime = millis();
    qtePos += qteDir;
    if (qtePos >= 8 || qtePos <= 0) {
      qteDir = -qteDir;
    }
  }
}

void resolveQTE() {
  boolean success = (qtePos == qteTarget1) || (qteTarget2 >= 0 && qtePos == qteTarget2);

  if (success && qteLockedMonster != null) {
    qteActive = false;
    qteSuccessFlash = 18;
    recoilShake = 16;
    muzzleFlash = 6;
    gunSoundTrigger = 2;
    if (myPort != null) myPort.write('Q');

    spawn3DBloodBurst(qteLockedMonster.x, qteLockedMonster.y - 60, qteLockedMonster.z, 65);
    killMonster(qteLockedMonster);
    radioDialogue = "通訊員 V-07：「完美超載處決！！高能電漿貫穿了目標！」";
    qteLockedMonster = null;
  } else {
    qteActive = false;
    jamTimer = 48;
    hitSoundTrigger = 3;
    if (qteLockedMonster != null) {
      qteLockedMonster.z = min(140, qteLockedMonster.z + 320);
    }
    qteLockedMonster = null;
    radioDialogue = "通訊員 V-07：「按歪了！槍管過熱卡彈，目標趁機突進了一大段！！」";
  }
}

// =========================================================================
// ★ 2D HUD、準星、QTE 軌道與迷因貼臉驚嚇 ★
// =========================================================================
void draw2DCrosshair() {
  noFill();
  stroke(jamTimer > 0 ? color(255, 150, 0) : color(255, 45, 55, 235));
  strokeWeight(2.5);
  float ringR = 26 + recoilShake * 2;
  ellipse(crosshairX, crosshairY, ringR * 2, ringR * 2);
  line(crosshairX - ringR - 10, crosshairY, crosshairX - ringR + 6, crosshairY);
  line(crosshairX + ringR - 6, crosshairY, crosshairX + ringR + 10, crosshairY);
  line(crosshairX, crosshairY - ringR - 10, crosshairX, crosshairY - ringR + 6);
  line(crosshairX, crosshairY + ringR - 6, crosshairX, crosshairY + ringR + 10);

  fill(255, 30, 40);
  noStroke();
  ellipse(crosshairX, crosshairY, 6, 6);

  if (jamTimer > 0) {
    fill(255, 165, 30);
    textAlign(CENTER);
    textSize(16);
    text("[ 槍管過熱冷卻中 ]", crosshairX, crosshairY - 40);
  }
}

void drawQTEOverlay() {
  float boxW = 680;
  float boxH = 128;
  float boxX = (width - boxW) / 2.0;
  float boxY = height - 225;

  fill(10, 12, 16, 235);
  stroke(245, 190, 45);
  strokeWeight(3);
  rect(boxX, boxY, boxW, boxH, 10);

  fill(245, 195, 50);
  textAlign(CENTER);
  textSize(18);
  text("⚡ 神經超載處決 QTE：光點重疊【黃色節點】時按【空白鍵】！ ⚡", width / 2.0, boxY + 28);

  float startX = boxX + 60;
  float spacing = (boxW - 120) / 8.0;
  float nodeY = boxY + 76;

  stroke(80, 90, 100);
  strokeWeight(4);
  line(startX, nodeY, startX + 8 * spacing, nodeY);

  for (int i = 0; i < 9; i++) {
    float nx = startX + i * spacing;
    boolean isTarget = (i == qteTarget1) || (qteTarget2 >= 0 && i == qteTarget2);

    if (i == qtePos) {
      fill(0, 235, 255, 70);
      noStroke();
      ellipse(nx, nodeY, 58, 58);
      stroke(220, 250, 255);
      strokeWeight(3);
      fill(0, 225, 255);
    } else if (isTarget) {
      fill(255, 210, 30, 65);
      noStroke();
      ellipse(nx, nodeY, 54, 54);
      stroke(255, 215, 50);
      strokeWeight(3);
      fill(245, 190, 30);
    } else {
      stroke(75, 85, 95);
      strokeWeight(2);
      fill(20, 24, 30);
    }
    ellipse(nx, nodeY, 36, 36);
  }
}

void drawTacticalHelmetHUD() {
  fill(185, 195, 205, 210);
  textAlign(LEFT);
  textSize(15);
  text(">> " + statusMsg, 36, 36);

  textAlign(RIGHT);
  String audioTag = soundEnabled ? "音訊:ON" : "音訊:OFF";
  text("3D 景深模式  |  威脅速度: LV." + monsterSpeedLevel + "  |  同時數量: " + spawnDensity + "  |  " + audioTag + "  [ESC 退出]", width - 36, 36);

  fill(12, 15, 20, 200);
  stroke(70, 80, 90);
  strokeWeight(2);
  rect(36, 56, 290, 64, 6);
  fill(170, 180, 190);
  textAlign(LEFT);
  textSize(14);
  text("宇航服裝甲完整度 // ARMOR HP", 50, 78);
  for (int i = 0; i < 9; i++) {
    noStroke();
    if (i < playerHP) {
      fill(playerHP <= 3 ? color(230, 35, 45) : color(0, 210, 235));
    } else {
      fill(35, 40, 45);
    }
    rect(50 + i * 29, 88, 23, 18, 2);
  }

  float chargePct = constrain(kills / (float)targetKills, 0, 1);
  fill(12, 15, 20, 200);
  stroke(70, 80, 90);
  rect(width - 326, 56, 290, 64, 6);
  fill(170, 180, 190);
  textAlign(LEFT);
  textSize(14);
  text("逃生艙點火充能 // ESCAPE CHARGE", width - 312, 78);
  fill(35, 40, 45);
  noStroke();
  rect(width - 312, 88, 260, 18, 2);
  fill(235, 180, 40);
  rect(width - 312, 88, 260 * chargePct, 18, 2);

  fill(10, 12, 16, 215);
  stroke(65, 72, 80);
  strokeWeight(2);
  rect(width * 0.14, height - 76, width * 0.72, 52, 6);
  fill(235, 230, 220);
  textAlign(CENTER);
  textSize(19);
  text(radioDialogue, width / 2.0, height - 43);
}

void drawCinematicVignette() {
  noFill();
  for (int i = 0; i < 14; i++) {
    float alpha = map(i, 0, 14, 185, 0);
    stroke(0, 0, 0, alpha);
    strokeWeight(22);
    rect(i * 14, i * 12, width - i * 28, height - i * 24);
  }
}

void draw3DJumpScare() {
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();
  background(frameCount % 3 == 0 ? color(165, 0, 12) : color(5, 5, 7));

  pushMatrix();
  translate(width/2.0 + random(-35, 35), height * 0.48 + random(-28, 28));
  scale(2.9);
  noStroke();

  if (scareMemeType == 1) {
    // 彩蛋貼臉 1：暗黑湯瑪士死盯鏡頭
    fill(225, 225, 220);
    ellipse(0, 0, 140, 140);
    fill(255, 20, 25);
    ellipse(-32, -22, 26, 26);
    ellipse(32, -22, 26, 26);
    fill(10);
    ellipse(-32, -22, 10, 10);
    ellipse(32, -22, 10, 10);
    stroke(20);
    strokeWeight(6);
    noFill();
    arc(0, 22, 85, 45, 0.1, PI - 0.1);
  } else if (scareMemeType == 2) {
    // 彩蛋貼臉 2：驚恐柴犬 Doge 大臉特寫
    fill(215, 165, 85);
    ellipse(0, 0, 150, 135);
    triangle(-65, -35, -45, -88, -18, -50);
    triangle(65, -35, 45, -88, 18, -50);
    fill(245, 235, 215);
    ellipse(0, 22, 85, 65);
    fill(255);
    ellipse(-32, -16, 28, 28);
    ellipse(32, -16, 28, 28);
    fill(15);
    ellipse(-36, -16, 12, 12); // 經典斜眼瞪視
    ellipse(28, -16, 12, 12);
    ellipse(0, 12, 22, 16);
  } else {
    // 原始恐怖異形貼臉
    fill(18, 12, 16);
    ellipse(0, 0, 120, 160);
    fill(58, 40, 46);
    ellipse(-12, -25, 80, 100);
    fill(2, 0, 2);
    ellipse(-28, -10, 32, 42);
    ellipse(28, -10, 32, 42);
    fill(255, 15, 25);
    ellipse(-28, -10, 9, 9);
    ellipse(28, -10, 9, 9);
    fill(10, 0, 2);
    ellipse(0, 42, 68, 52);
    fill(235, 228, 215);
    for (int t = -24; t <= 24; t += 10) {
      triangle(t - 4, 18, t + 4, 18, t, 36);
      triangle(t - 4, 66, t + 4, 66, t, 48);
    }
  }
  popMatrix();

  fill(255, 240, 220);
  textAlign(CENTER);
  textSize(50);
  if (scareMemeType == 1) text("！！嗚嗚——！湯瑪士來找你了！！", width/2, height * 0.88);
  else if (scareMemeType == 2) text("！！SUCH SCARE！VERY HORROR！！", width/2, height * 0.88);
  else text("！！警告：生物突破隔離區！！", width/2, height * 0.88);
}

void draw2DIntroScreen() {
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();
  background(8, 10, 14);
  fill(14, 18, 24, 235);
  stroke(185, 25, 35);
  strokeWeight(3);
  rect(width * 0.12, height * 0.14, width * 0.76, height * 0.72, 10);

  fill(220, 35, 45);
  textAlign(CENTER);
  textSize(28);
  text("【3D 深空救援日誌 // 冥河號生物隔離失效 - 0" + (storyPage + 1) + " / 03】", width/2, height * 0.23);

  fill(235, 230, 220);
  textSize(23);
  if (storyPage == 0) {
    text("「貨艙裡的未知深空生命體突破了鈦合金隔離艙……」", width/2, height * 0.42);
    text("「整條 3D 金屬走廊警報紅燈閃爍，除了恐怖異形，似乎還混入了奇怪的迷因生物！」", width/2, height * 0.50);
  } else if (storyPage == 1) {
    text("「你逃進了最後一艘逃生艙，但推進器需要時間完成點火充能！」", width/2, height * 0.42);
    text("「善用隨準星移動的 3D 手電筒光束照亮黑暗走廊，阻止它們靠近！」", width/2, height * 0.50);
  } else {
    text("【作戰指令】搖桿控制「紅色準星」瞄準，切換英文輸入法後按【空白鍵】開火！", width/2, height * 0.42);
    text("觸發【黃點 QTE】時，在光點重疊黃色節點的瞬間按【空白鍵】即可秒殺處決！", width/2, height * 0.50);
  }

  fill(235, 185, 50);
  textSize(19);
  text(">> 按【空白鍵】或點擊滑鼠左鍵進入 3D 走廊 >>", width/2, height * 0.76);
}

void draw2DEndingScreen() {
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();
  background(8, 10, 14);
  fill(14, 18, 24, 240);
  stroke(gameOutcome == 1 ? color(235, 185, 45) : color(200, 25, 35));
  strokeWeight(4);
  rect(width * 0.16, height * 0.22, width * 0.68, height * 0.56, 12);

  textAlign(CENTER);
  if (gameOutcome == 1) {
    fill(235, 190, 50);
    textSize(38);
    text("★ 逃生艙推進器點火成功！你活下來了！ ★", width/2, height * 0.36);
    fill(230, 235, 240);
    textSize(22);
    text("擊殺目標數：" + kills + " 隻  |  剩餘裝甲血量：" + playerHP + " / 9", width/2, height * 0.48);
  } else {
    fill(220, 35, 45);
    textSize(38);
    text("✖ 氣密艙遭攻破 // 任務失敗 ✖", width/2, height * 0.36);
    fill(200, 205, 210);
    textSize(22);
    text("你在 3D 走廊深處被異形與迷因大軍吞噬了……（擊殺數：" + kills + " / " + targetKills + "）", width/2, height * 0.48);
  }

  fill(170, 180, 190);
  textSize(19);
  text(">> 按【空白鍵】或 [R] 鍵重新開始挑戰 <<", width/2, height * 0.66);
}

void draw2DAdminOverlay() {
  hint(DISABLE_DEPTH_TEST);
  camera();
  noLights();
  background(8, 10, 14);
  fill(14, 17, 22);
  stroke(210, 35, 45);
  strokeWeight(3);
  rect(width * 0.18, height * 0.16, width * 0.64, height * 0.68, 10);

  fill(210, 35, 45);
  textAlign(CENTER);
  textSize(28);
  text("// 最高權限覆寫：3D 戰術模擬參數控制台 //", width/2, height * 0.25);

  textSize(26);
  fill(adminCursor == 0 ? color(235, 190, 50) : color(130, 140, 150));
  text((adminCursor == 0 ? ">> " : "   ") + "[ 怪物移動速度 (01 - 10) ] : < 第 " + nf(monsterSpeedLevel, 2) + " 級 >", width/2, height * 0.40);

  fill(adminCursor == 1 ? color(235, 190, 50) : color(130, 140, 150));
  text((adminCursor == 1 ? ">> " : "   ") + "[ 同時出現數量 (01 - 03) ] : < 0" + spawnDensity + " 隻 >", width/2, height * 0.50);

  String sndText = soundEnabled ? "開啟 (ON)" : "靜音 (OFF)";
  fill(adminCursor == 2 ? color(235, 190, 50) : color(130, 140, 150));
  text((adminCursor == 2 ? ">> " : "   ") + "[ 恐怖音效與槍聲開關 ] : < " + sndText + " >", width/2, height * 0.60);

  fill(180, 190, 200);
  textSize(18);
  text("搖桿【上/下】切換項目  |  搖桿【左/右】調整數值  |  【按下搖桿】套用並返回", width/2, height * 0.74);
}

void resetFullGame() {
  playerHP = 9;
  kills = 0;
  gameOutcome = 0;
  lastScareKill = -1;
  qteActive = false;
  qteLockedMonster = null;
  jamTimer = 0;
  monsters.clear();
  bloodParticles.clear();
  screenBloodSplats.clear();
  if (myPort != null) myPort.write('9');
  spawnMonsterWave();
}

void spawnMonsterWave() {
  float spawnX = width/2.0 + random(-240, 240);
  float spawnY = height/2.0 + 185;
  // 65% 機率生成恐怖異形 (0~2)，35% 機率生成迷因彩蛋怪物 (3~5)
  int mType = (random(1) < 0.38) ? int(random(3, 6)) : int(random(0, 3));
  monsters.add(new HorrorEntity3D(spawnX, spawnY, mType));
}

void startRealisticHorrorAudio() {
  Thread audioThread = new Thread(new Runnable() {
    public void run() {
      try {
        float sampleRate = 44100;
        AudioFormat af = new AudioFormat(sampleRate, 16, 2, true, false);
        DataLine.Info info = new DataLine.Info(SourceDataLine.class, af);
        SourceDataLine sdl = (SourceDataLine) AudioSystem.getLine(info);
        sdl.open(af, 4096);
        sdl.start();

        while (audioRunning) {
          if (!soundEnabled) {
            Thread.sleep(80);
            continue;
          }

          int chunkMs = 110;
          int numSamples = (int)((chunkMs / 1000.0) * sampleRate);
          byte[] buf = new byte[numSamples * 4];

          double droneFreq = darkDroneFreqs[(bgmStep / 3) % darkDroneFreqs.length];
          int gunType = gunSoundTrigger;
          int hitType = hitSoundTrigger;
          if (gunSoundTrigger > 0) gunSoundTrigger = 0;
          if (hitSoundTrigger > 0) hitSoundTrigger = 0;

          for (int i = 0; i < numSamples; i++) {
            double t = i / sampleRate;
            double progress = (double)i / numSamples;

            double beatEnv = ((bgmStep % 3) == 0) ? (1.0 - progress * 0.7) : 0.35;
            double signal = 0.25 * beatEnv * Math.sin(2.0 * Math.PI * droneFreq * t);

            if (gunType > 0) {
              double gunEnv = Math.pow(1.0 - progress, gunType == 2 ? 1.5 : 2.2);
              double sweepFreq = (gunType == 2 ? 680.0 : 320.0) * (1.0 - progress * 0.75);
              double boom = Math.sin(2.0 * Math.PI * sweepFreq * t);
              double crack = (Math.random() * 2.0 - 1.0) * 0.85;
              signal += (boom * 0.65 + crack * 0.6) * gunEnv;
            }

            if (hitType > 0) {
              if (hitType == 4) {
                // 土撥鼠魔性高音尖叫「啊啊啊——」
                double scream = Math.sin(2.0 * Math.PI * (920.0 + Math.sin(progress * 20.0) * 80.0) * t);
                signal += scream * 0.55 * (1.0 - progress * 0.3);
              } else if (hitType == 5) {
                // 暗黑湯瑪士雙音火車汽笛聲
                double whistle = 0.5 * Math.sin(2.0 * Math.PI * 523.25 * t) + 0.5 * Math.sin(2.0 * Math.PI * 659.25 * t);
                signal += whistle * 0.55 * (1.0 - progress * 0.4);
              } else {
                double f = (hitType == 2) ? 1350.0 : ((hitType == 3) ? 110.0 : 190.0);
                double screech = Math.sin(2.0 * Math.PI * f * t);
                signal += screech * 0.45 * (1.0 - progress);
              }
            }

            short sampleVal = (short)(constrain((float)(signal * 24000.0), -32000, 32000));
            int idx = i * 4;
            buf[idx]     = (byte)(sampleVal & 0xFF);
            buf[idx + 1] = (byte)((sampleVal >> 8) & 0xFF);
            buf[idx + 2] = (byte)(sampleVal & 0xFF);
            buf[idx + 3] = (byte)((sampleVal >> 8) & 0xFF);
          }

          sdl.write(buf, 0, buf.length);
          bgmStep++;
        }
        sdl.drain();
        sdl.close();
      } catch (Exception e) {
        println("Audio skipped: " + e.getMessage());
      }
    }
  });
  audioThread.setDaemon(true);
  audioThread.start();
}

void exit() {
  audioRunning = false;
  super.exit();
}

void serialEvent(Serial myPort) {
  String inString = myPort.readStringUntil('\n');
  if (inString != null) {
    inString = trim(inString);
    int[] data = int(split(inString, ','));
    if (data.length == 8) {
      joyDX = data[0];
      joyDY = data[1];
      if (data[2] == 1) joyBtnTriggered = true;
      sysState = data[3];
      monsterSpeedLevel = data[4];
      spawnDensity = data[5];
      soundEnabled = (data[6] == 1);
      adminCursor = data[7];
    }
  }
}
