// ================================================================
// Manchester Receiver (Auto-Baud / Adaptive Speed)
// 无论 FPGA 跑多快，Arduino 自动测量并跟随
// ================================================================

const int RX_PIN = 2; 

void setup() {
  // 尽量用高速串口，防止打印卡死
  Serial.begin(2000000); 
  pinMode(RX_PIN, INPUT);
  Serial.println("System Ready. Waiting for FPGA...");
}

void loop() {
  // 1. 等待 Preamble 的开始 (Line goes High)
  // -------------------------------------------------------
  // 曼彻斯特空闲是 Low。Preamble 第一位是 1 (High->Low)。
  while (digitalRead(RX_PIN) == LOW);

  // 2. 自动测量波特率 (Auto-Baud)
  // -------------------------------------------------------
  // Preamble 0xAA (1010...) 的波形特征是：
  // High(半位) -> [Low(半位) + Low(半位)] -> High(半位)...
  // 中间那个 "Low + Low" 的宽度，正好等于 1 个完整的 Bit 周期 (T)。
  
  // pulseIn(RX_PIN, LOW) 会等待引脚变 Low，开始计时，变 High 结束计时。
  // 这正好能帮我们量出这个 "长低电平" 的宽度。
  // 超时设为 50000us (50ms)，防止死等。
  unsigned long measured_period = pulseIn(RX_PIN, LOW, 50000);
  
  // 3. 安全检查
  // -------------------------------------------------------
  // 如果超时(返回0)或者测到的脉冲太短(噪音)，就放弃
  if (measured_period < 10) return; 

  // 4. 寻找帧头 (Sync Hunt)
  // -------------------------------------------------------
  // 现在我们有了 FPGA 的精确速度 (measured_period)。
  // 我们刚才测量完，正处于上升沿 (Rising Edge) 的时刻。
  // 我们进入"盲收模式"，不断移位，直到拼出 0xD5。
  
  // 补偿值：代码循环和 digitalRead 也是要时间的。
  // 经验公式：周期减去 5-8us 左右。
  int bit_delay = measured_period - 6; 
  
  // 对齐延时：刚才 pulseIn 结束于上升沿。
  // 下一位数据差不多在 1.25T 之后采样最稳。
  // 先延时一个 T，让它对齐到下一个位的节奏。
  delayMicroseconds(measured_period);

  uint8_t shift_reg = 0;
  bool sync_found = false;
  
  // 尝试在接下来的 16 个位里寻找帧头 (Preamble通常8位+Sync8位，够了)
  for (int i = 0; i < 32; i++) { // 多找几位以防万一
    int val = digitalRead(RX_PIN);
    int bit = !val; // 曼彻斯特解码: Low->1, High->0
    
    shift_reg = (shift_reg << 1) | bit;
    
    // 检查是否匹配帧头 0xD5 (11010101)
    if (shift_reg == 0xD5) {
      sync_found = true;
      break;
    }
    
    // 等待下一位
    delayMicroseconds(bit_delay);
  }

  // 5. 如果找到了帧头，用同样的速度读数据
  // -------------------------------------------------------
  if (sync_found) {
    // Serial.print("Speed: "); Serial.print(measured_period); Serial.println(" us"); // 调试用
    
    Serial.print("Data: ");
    // 读 8 个字节
    for (int b = 0; b < 8; b++) {
      uint8_t byteVal = 0;
      for (int i = 0; i < 8; i++) {
        delayMicroseconds(bit_delay); // 等待一位
        int val = digitalRead(RX_PIN);
        byteVal = (byteVal << 1) | (!val);
      }
      printHex(byteVal);
      Serial.print(" ");
    }
    Serial.println();
  }
}

void printHex(uint8_t num) {
  if (num < 16) Serial.print("0");
  Serial.print(num, HEX);
}