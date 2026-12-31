// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An always_comb reading back what it wrote at an index not known, of a value without a flat bit
// layout, is no combinational loop. It still is run by changes of what others write.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct {
    logic [7:0] a;
    logic [4:0] b;
  } st_t;
  typedef struct {
    st_t e[2];
    logic [7:0] z;
  } nest_t;

  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire [1:0] i = crc[1:0];
  wire [1:0] j = crc[9:8];
  wire [7:0] x = crc[20:13];
  wire [7:0] y = crc[31:24];

  // One element, and two
  st_t one[4];
  st_t two[4];
  logic [7:0] one_a;
  logic [7:0] two_a;
  logic [7:0] two_na;
  always_comb begin
    one[i].a = x;
    one_a = one[i].a;
  end
  always_comb begin
    two[i].a = x;
    two[~i].a = y;
    two_a = two[i].a;
    two_na = two[~i].a;
  end

  // All elements, then one
  st_t all[4];
  logic [7:0] all_a;
  always_comb begin
    for (int k = 0; k < 4; ++k) all[k].a = 8'(k);
    all[i].a = x;
    all_a = all[j].a;
  end

  // Bits of a member
  st_t bits[4];
  logic [7:0] bits_a;
  always_comb begin
    bits[i].a[3:0] = x[3:0];
    bits[i].a[7:4] = y[3:0];
    bits_a = bits[i].a;
  end

  // Nested
  nest_t nest[2];
  logic [7:0] nest_a;
  logic [7:0] nest_z;
  always_comb begin
    nest[i[0]].e[j[0]].a = x;
    nest[i[0]].z = y;
    nest_a = nest[i[0]].e[j[0]].a;
    nest_z = nest[i[0]].z;
  end

  // Elements that are not packed
  string str[4];
  int str_len;
  real rl[4];
  int rl_int;
  always_comb begin
    str[i] = $sformatf("%0d", x);
    str_len = str[i].len();
  end
  always_comb begin
    rl[i] = real'(x);
    rl_int = $rtoi(rl[i]);
  end

  // Many elements
  st_t mem[128][64];
  logic [7:0] mem_a;
  always_comb begin
    mem[7'(x)][6'(y)].a = y;
    mem_a = mem[7'(x)][6'(y)].a;
  end

  // Other bits of the member are driven elsewhere, and change alone
  logic [3:0] late = 0;
  always @(negedge clk) late <= late + 4'd3;
  st_t part;
  logic [7:0] part_a;
  assign part.a[7:4] = late;
  always_comb begin
    part.a[3:0] = x[3:0];
    part_a = part.a;
  end

  // Another process writes what is read back, so it still runs this one
  // verilator lint_off MULTIDRIVEN
  // verilator lint_off UNOPTFLAT
  st_t shared[4];
  // verilator lint_on UNOPTFLAT
  // verilator lint_on MULTIDRIVEN
  logic [7:0] shared_a;
  assign shared[3].a = {4'h5, late};
  always_comb begin
    shared[2'(i % 3)].a = x;
    shared_a = shared[3].a;
  end

  always @(negedge clk) begin
    #1;
    `checkh(one_a, x);
    `checkh(two_a, x);
    `checkh(two_na, y);
    `checkh(all_a, (i == j) ? x : 8'(j));
    `checkh(bits_a, {y[3:0], x[3:0]});
    `checkh(nest_a, x);
    `checkh(nest_z, y);
    `checkh(str_len, (x >= 100) ? 3 : (x >= 10) ? 2 : 1);
    `checkh(rl_int, 32'(x));
    `checkh(mem_a, y);
    `checkh(part_a, {late, x[3:0]});
    `checkh(shared_a, {4'h5, late});
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc[0]) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
