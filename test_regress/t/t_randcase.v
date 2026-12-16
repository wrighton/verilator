// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
`define check_within_30_percent(gotv,val) `check_range((gotv), (val) * 70 / 100, (val) * 130 / 100)
// verilog_format: on

module t;

  localparam int COUNT = 1000;

  int v;
  int counts[8];

  function int randfunc();
    int i;
    randcase
      0: i = 50;  // Never
      1: i = 100;
    endcase
    return i;
  endfunction

  initial begin
    if (randfunc() != 100) $stop;

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        0: ;  // Never
        0: counts[0]++;  // Never
        1: counts[1]++;
      endcase
    end
    `check_range(counts[0], 0, 0);
    `check_range(counts[1], COUNT, COUNT);

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        i - i: counts[0]++;  // Never
        i + i + 1: counts[1]++;
      endcase
    end
    `check_range(counts[0], 0, 0);
    `check_range(counts[1], COUNT, COUNT);

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        1: counts[0]++;  // Never
        4: counts[1]++;
      endcase
    end
    `check_within_30_percent(counts[0], (COUNT * 1 / 5));
    `check_within_30_percent(counts[1], (COUNT * 4 / 5));

    //
    for (int i = 0; i < 8; ++i) counts[i] = 0;
    for (int i = 0; i < COUNT; ++i) begin
      randcase
        2: counts[0]++;  // Never
        2: counts[1]++;  // Never
        1: counts[2]++;  // Never
        1: counts[3]++;  // Never
        1: counts[4]++;  // Never
        1: counts[5]++;  // Never
        1: counts[6]++;  // Never
        1: counts[7]++;  // Never
      endcase
    end
    `check_within_30_percent(counts[0], (COUNT * 2 / 10));
    `check_within_30_percent(counts[1], (COUNT * 2 / 10));
    `check_within_30_percent(counts[2], (COUNT * 1 / 10));
    `check_within_30_percent(counts[7], (COUNT * 1 / 10));

    // Weights wider than 32 bits keep their precision (IEEE 1800-2023 18.16)
    begin
      bit [32:0] w33;
      w33 = 33'h1_0000_0000;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          w33: counts[0]++;
          1: counts[1]++;  // Essentially never
        endcase
      end
      `check_range(counts[1], 0, 1);
    end
    begin
      typedef bit [39:0] weight_t;
      weight_t w40;
      w40 = 40'h10_0000_0000;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          w40: counts[0]++;
          w40 * 3: counts[1]++;
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 1 / 4));
      `check_within_30_percent(counts[1], (COUNT * 3 / 4));
    end
    begin
      // Each weight is unsigned
      longint wneg;
      wneg = -64'sh1_0000_0000;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          wneg: counts[0]++;
          1: counts[1]++;  // Essentially never
        endcase
      end
      `check_range(counts[1], 0, 1);
    end
    begin
      // The sum of the weights does not overflow
      longint unsigned wtop;
      wtop = 64'hffff_ffff_ffff_fff1;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          wtop: counts[0]++;
          wtop: counts[1]++;
          1: counts[2]++;  // Essentially never
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 1 / 2));
      `check_within_30_percent(counts[1], (COUNT * 1 / 2));
      `check_range(counts[2], 0, 1);
    end
    begin
      bit [69:0] w70;
      w70 = 70'h1 << 66;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          w70: counts[0]++;
          w70 * 3: counts[1]++;
          1: counts[2]++;  // Essentially never
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 1 / 4));
      `check_within_30_percent(counts[1], (COUNT * 3 / 4));
      `check_range(counts[2], 0, 1);
    end

    begin
      bit [4063:0] w4064;
      w4064 = 3;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          w4064: counts[0]++;
          2: counts[1]++;
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 3 / 5));
      `check_within_30_percent(counts[1], (COUNT * 2 / 5));
    end
    begin
      // A weight wider than 4064 bits is truncated
      bit [4064:0] w4065;
      w4065 = 3;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          // verilator lint_off WIDTHTRUNC
          w4065: counts[0]++;
          // verilator lint_on WIDTHTRUNC
          2: counts[1]++;
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 3 / 5));
      `check_within_30_percent(counts[1], (COUNT * 2 / 5));
    end
    begin
      // A real weight is converted to a 32-bit integer
      real wr;
      wr = 3.0;
      for (int i = 0; i < 8; ++i) counts[i] = 0;
      for (int i = 0; i < COUNT; ++i) begin
        randcase
          // verilator lint_off REALCVT
          wr: counts[0]++;
          // verilator lint_on REALCVT
          1: counts[1]++;
        endcase
      end
      `check_within_30_percent(counts[0], (COUNT * 3 / 4));
      `check_within_30_percent(counts[1], (COUNT * 1 / 4));
    end

    //
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
