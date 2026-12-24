// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Positions known only at run time, all outside the vectors below
  int pos[] = '{9, 10, 16, 1000, 65537, -1};

  // Constant functions writing bits out of range, alone or with bits in range
  function automatic bit [7:0] set_pair(int k);
    bit [15:8] v;
    v = '0;
    v[k+:2] = 2'b11;
    return v;
  endfunction
  function automatic bit [7:0] set_negative(int k);
    bit [7:0] v;
    v = '0;
    v[k] = 1'b1;
    return v;
  endfunction
  function automatic bit [7:0] set_unsigned(int unsigned k);
    bit [7:0] v;
    v = '0;
    v[k] = 1'b1;
    return v;
  endfunction
  localparam bit [7:0] SET_BELOW = set_pair(-1);
  localparam bit [7:0] SET_LOW = set_pair(7);
  localparam bit [7:0] SET_TOP = set_pair(15);
  // verilator lint_off WIDTHTRUNC
  function automatic bit get_bit(longint k);
    bit [7:0] v;
    v = '1;
    return v[k];
  endfunction
  // verilator lint_on WIDTHTRUNC
  localparam bit GET_NEGATIVE = get_bit(-1);
  localparam bit GET_FAR = get_bit(64'h1_0000_0000);
  localparam bit [7:0] SET_NEGATIVE = set_negative(-1);
  localparam bit [7:0] SET_HUGE = set_unsigned(32'h8000_0000);

  // Positions with nested guarded selects, evaluated once, outside procedural code
  bit [23:-8] nest_v;
  int nest_k;
  wire [3:0] nest_y = nest_v[nest_v[nest_v[nest_v[nest_k+:5]+:5]+:5]+:4];
  int nest_events;
  always @(nest_v[nest_v[nest_v[nest_k+:5]+:5]+:5]) ++nest_events;
  int nest_j;
  wire [2:0] nest_p = nest_v[nest_v[nest_v[nest_j+:5]+:5]+:3];

  int calls;
  function automatic bit [1:0] pick();
    ++calls;
    return 2'd2;
  endfunction
  function automatic int pick_int();
    ++calls;
    return 2;
  endfunction

  function automatic int set_one(output bit b);
    b = 1'b1;
    return 7;
  endfunction

  // Output arguments wider than the vectors whose part-selects they are connected to
  task automatic set_wide(output bit [69:0] o);
    o = {6'h2a, 64'h0123_4567_89ab_cdef};
  endtask
  function automatic int set_wide_ret(output bit [69:0] o);
    o = {6'h2a, 64'h0123_4567_89ab_cdef};
    return 3;
  endfunction
  task automatic add_one(inout bit [2:0] io);
    io = io + 3'd1;
  endtask
  task automatic inc_wide(inout bit [69:0] io);
    io = io + 70'd1;
  endtask
  task automatic set_bit3(inout logic [69:0] io);
    io = io | 70'h8;
  endtask
  task automatic inc_wide_late(inout bit [69:0] io);
    #1;
    io = io + 70'd1;
  endtask
  function automatic bit [6:0] inc_wide_ret(inout bit [69:0] io);
    io = io + 70'd1;
    return 7'h40;
  endfunction
  function automatic bit [6:0] inc_wide_two(inout bit [69:0] a, inout bit [69:0] b);
    a = a + 70'd1;
    b = b + 70'd2;
    return 7'h40;
  endfunction
  task automatic flip_bit(inout bit b);
    b = !b;
  endtask
  bit [4:0] got5;
  task automatic change5(inout bit [4:0] p);
    got5 = p;
    p = 5'b01110;
  endtask
  function automatic bit set5(inout bit [4:0] p);
    got5 = p;
    p = '1;
    return 1'b1;
  endfunction
  bit [7:0] dflt_v;
  int dflt_k;
  task automatic change5_dflt(inout bit [4:0] p = dflt_v[dflt_k+:5]);
    got5 = p;
    p = 5'b01110;
  endtask
  function automatic int set5_dflt(inout bit [4:0] p = dflt_v[dflt_k+:5]);
    p = '1;
    return 3;
  endfunction
  real got_r;
  int got_i;
  bit [6:0] dflt_v7;
  bit signed [3:0] dflt_s4;
  // verilator lint_off SELRANGE
  // verilator lint_off WIDTH
  task automatic fill8_dflt(inout bit [7:0] p = dflt_v7[dflt_k+:8]);
    p = '1;
  endtask
  task automatic fill6_dflt(inout bit [5:0] p = dflt_v[dflt_k+:4]);
    p = '1;
  endtask
  bit [2:0] dflt_q3;
  logic [6:0] dflt_l7;
  task automatic fill_cat_dflt(inout bit [10:0] p = {dflt_v7[dflt_k+:8], dflt_q3});
    p = '1;
  endtask
  task automatic fill8l_dflt(inout logic [7:0] p = dflt_l7[dflt_k+:8]);
    p = '1;
  endtask
  bit [3:0] got4;
  task automatic set4_dflt(inout bit [3:0] p = dflt_v);
    got4 = p;
    p = p + 4'h1;
  endtask
  task automatic set4_dflt_sel(inout bit [3:0] p = dflt_v[3:0]);
    p = p + 4'h1;
  endtask
  int dflt_i;
  real dflt_r;
  task automatic inc_real_dflt(inout real p = dflt_i);
    got_r = p;
    p = p + 1.0;
  endtask
  // verilator lint_off REALCVT
  task automatic inc_int_dflt(inout int p = dflt_r);
    got_i = p;
    p = p + 1;
  endtask
  // verilator lint_on REALCVT
  task automatic set8_dflt(inout bit [7:0] p = dflt_s4);
    p = 8'h35;
  endtask
  // verilator lint_on WIDTH
  // verilator lint_on SELRANGE
  task automatic change5_dflt_impure(inout bit [4:0] p = dflt_v[next_pos(1)+:5]);
    got5 = p;
    p = 5'b01110;
  endtask
  task automatic set8(output bit [7:0] o);
    o = 8'hff;
  endtask
  task automatic inc8(inout bit [7:0] o);
    o = o + 8'h11;
  endtask
  function automatic int set8_ret(output bit [7:0] o);
    o = 8'hff;
    return 7;
  endfunction
  task automatic set12(output bit [11:0] o);
    o = 12'hb2d;
  endtask
  task automatic set3(output bit [2:0] o);
    o = 3'b101;
  endtask
  task automatic set4s(output bit signed [3:0] o);
    o = -4'sd5;
  endtask
  task automatic set4_twice(output bit [3:0] o, output bit [3:0] p);
    o = 4'b1001;
    p = 4'b1010;
  endtask
  task automatic set_reals(output int i, output real r, inout real x, inout bit [3:0] p);
    i = 7;
    r = 2.0;
    x = x + 1.0;
    p = 4'h9;
  endtask
  task automatic inc10_set4(inout bit [9:0] o, inout bit [3:0] p);
    o = o + 10'h1;
    p = 4'h9;
  endtask
  task automatic inc6(inout bit [5:0] o);
    o = o + 6'h1;
  endtask
  task automatic inc10(inout bit [9:0] o);
    o = o + 10'h1;
  endtask
  task automatic inc_wide_twice(inout bit [6:0] v, input int k);
    // verilator lint_off SELRANGE
    inc_wide(v[k+:70]);
    inc_wide(v[k+:70]);
    // verilator lint_on SELRANGE
  endtask

  logic [7:0] forced;
  logic [7:0] driver = 8'h00;
  wire [7:0] driven = driver;

  let low_nibble(a) = a[3:0];

  // Wide vectors, each followed by a vector of ones a read past its end would show
  // verilator lint_off ASCRANGE
  bit [0:127] wide_asc;
  // verilator lint_on ASCRANGE
  bit [127:0] wide_asc_ones;
  bit [127:0] wide_desc;
  bit [127:0] wide_desc_ones;

  int draws;

  function automatic int next_pos(int value);
    ++draws;
    return value;
  endfunction

  // A continuous assignment of a part-select partly below the vector
  bit [7:0] part_cont;
  // verilator lint_off SELRANGE
  assign part_cont[1-:3] = 3'b101;
  // verilator lint_on SELRANGE
  typedef struct packed {
    bit [3:0] hi;
    bit [7:0] f;
    bit [3:0] lo;
  } part_s;

  // Clocked nonblocking assignments of part-selects partly below the vector, among others to
  // the same vector, of a vector also written by blocking assignments, of array elements, and
  // in a loop
  logic part_clk = 0;
  int part_k;
  int part_n;
  bit [7:0] part_nba;
  bit [7:0] part_mixed;
  bit [7:0] part_big[64];
  bit [7:0] part_loop[64];
  always @(posedge part_clk) begin
    part_nba[7] <= 1'b1;
    part_nba[part_k-:3] <= 3'b011;
    part_nba[2] <= 1'b1;
  end
  always @(posedge part_clk) begin
    part_mixed[part_k-:3] <= 3'b011;
    part_mixed[6] <= 1'b1;
  end
  always @(posedge part_clk) begin
    part_big[3][7] <= 1'b1;
    part_big[part_n][part_k-:3] <= 3'b011;
    part_big[3][5] <= 1'b1;
  end
  always @(posedge part_clk) begin
    for (int i = 0; i < part_n; ++i) part_loop[i][part_k-:3] <= 3'b011;
    part_loop[1][7] <= 1'b1;
  end
  // A combinational part-select of a packed array element, partly below it
  bit [1:0] part_sel;
  bit [1:0][3:0] part_comb;
  always_comb begin
    part_comb = '0;
    part_comb[1][int'(part_sel)-1-:3] = 3'b111;
  end
  // ... and in a loop, at positions known once unrolled
  bit [7:0] part_comb_loop;
  always_comb begin
    part_comb_loop = '0;
    for (int i = -1; i < 2; ++i) part_comb_loop[i*2-:3] = {part_sel[0], 2'b11};
  end
  // Part-selects written at positions known once propagated: partly below the vector, and by a
  // nonblocking assignment, far above it once the function is inlined
  function automatic bit [39:0] part_id(bit [39:0] x);
    return x;
  endfunction
  initial begin
    int known;
    bit [7:0] known_v;
    bit [39:0] far_idx;
    bit [36:0] shifted_idx;
    // verilator lint_off ASCRANGE
    logic [-2147483631:-2147483638] far_v;
    bit [-76:-45] far_w;
    // verilator lint_on ASCRANGE
    known = -1;
    known_v = 8'h00;
    known_v[known+:3] = 3'b110;
    `checkh(known_v, 8'h03);
    // ... far below, of an offset vector, by a position whose low bits are known zero
    shifted_idx = '1;
    far_v = 8'h5a;
    far_v[(shifted_idx << 64'h20)-:3] = 3'b111;
    `checkh(far_v, 8'h5a);
    // ... a constant one below an ascending offset vector, by a value wider than it
    far_w = 32'h97f6_b1c8;
    // verilator lint_off SELRANGE
    far_w[-40'sd64-:33] <= 33'h1_9f65_1be3;
    // verilator lint_on SELRANGE
    #1;
    `checkh(far_w, 32'hdf1e_b1c8);
    far_idx = '0;
    far_v = 8'h90;
    far_v[part_id(far_idx << 64'h1_0000_0000)-:3] <= 3'b010;
    #1;
    `checkh(far_v, 8'h90);
  end
  // A part-select of an element at a variable position of a packed array as wide as a quad,
  // assigned from part of a wider vector, so the positions add up in a quad
  logic [127:0] quad_q;
  logic [1:0] quad_idx;
  logic [3:0][15:0] quad_w;
  logic [3:0] quad_o;
  assign quad_w = quad_q[63:0];
  assign quad_o = quad_w[quad_idx-1][15:12];
  initial begin
    quad_q = 128'h0123_4567_89ab_cdef_fedc_ba98_7654_3210;
    for (int i = 1; i < 4; ++i) begin
      quad_idx = 2'(i);
      #1;
      `checkh(quad_o, quad_q[(i-1)*16+12+:4]);
    end
  end
  // Continuous assignments of part-selects at variable positions partly out of range, of a
  // packed array element and of a vector
  logic [1:0] cont_k2;
  int cont_ks;
  logic [3:0][3:0] cont_pa;
  logic [3:0][3:0] cont_pb;
  bit [7:0] cont_v;
  assign cont_pa[2][cont_k2+:3] = 3'b111;
  assign cont_pb[2][cont_ks-:3] = 3'b111;
  assign cont_v[cont_ks-:3] = 3'b111;
  initial begin
    cont_k2 = 2'(pos[0] - 6);
    cont_ks = pos[0] - 8;
    #1;
    `checkh(cont_pa, 16'h0800);
    `checkh(cont_pb, 16'h0300);
    `checkh(cont_v, 8'h03);
  end
  // A wide part-select written partly below the vector by a concatenation, at a position known
  // once propagated from a constant struct member, of a descending and an ascending vector
  typedef struct packed {
    bit [7:0] base;
    bit [7:0] dyn;
  } late_s;
  late_s late_cfg;
  bit [7:0] late_dyn;
  bit [3:0] late_hi;
  bit [3:0] late_lo;
  bit [99:0] late_a;
  bit [99:0] late_o;
  // verilator lint_off ASCRANGE
  bit [0:99] late_asc;
  // verilator lint_on ASCRANGE
  assign late_cfg = '{base: 8'd3, dyn: late_dyn};
  always_comb begin
    late_o = late_a;
    late_o[late_cfg.base-:8] = {late_hi, late_lo};
  end
  always_comb begin
    late_asc = late_a;
    late_asc[late_cfg.base+8'd93+:8] = {late_hi, late_lo};
  end
  initial begin
    late_a = {25{4'h9}};
    for (int i = 0; i < 4; ++i) begin
      late_dyn = 8'(i);
      late_hi = 4'(i * 5 + 1);
      late_lo = 4'(i * 3 + 2);
      #1;
      `checkh(late_o, {late_a[99:4], late_hi});
      `checkh(late_asc, {late_a[99:4], late_hi});
    end
  end
  // Forcing and releasing a constant part-select partly out of range, also of a packed array
  // element next to a forced bit of another
  logic [7:0] force_v;
  logic [3:0][7:0] force_pa;
  initial begin
    force_v = 0;
    // verilator lint_off SELRANGE
    force force_v[1-:3] = 3'b111;
    #1;
    `checkh(force_v, 8'h03);
    release force_v[1-:3];
    // verilator lint_on SELRANGE
    force_v = 8'h00;
    #1;
    `checkh(force_v, 8'h00);
    force_pa = 0;
    force force_pa[3][0] = 1'b1;
    // verilator lint_off SELRANGE
    force force_pa[2][6+:3] = 3'b111;
    #1;
    `checkh(force_pa, 32'h01c0_0000);
    release force_pa[2][6+:3];
    // verilator lint_on SELRANGE
    force_pa = 0;
    #1;
    `checkh(force_pa, 32'h0100_0000);
  end
  // Nonblocking assignments with an intra-assignment delay of part-selects partly out of range
  logic [7:0] dly_v;
  logic [3:0][7:0] dly_pa;
  int dly_k;
  initial begin
    dly_v = 0;
    dly_pa = 0;
    dly_k = pos[0] - 8;
    dly_v[dly_k-:3] <= #1 3'b111;
    dly_pa[2][dly_k-:3] <= #1 3'b111;
    #2;
    `checkh(dly_v, 8'h03);
    `checkh(dly_pa, 32'h0003_0000);
    dly_k = pos[0] - 3;
    dly_pa = 0;
    dly_pa[2][dly_k+:3] <= #1 3'b111;
    #2;
    `checkh(dly_pa, 32'h00c0_0000);
  end
  // Part-selects at unsigned positions known once a loop is unrolled, partly above a narrow
  // vector and an element of an unpacked array
  logic [2:0] late_v;
  logic [2:0] late_mem[3];
  logic [2:0] late_val;
  logic [1:0] late_p;
  initial begin
    late_val = 3'(pos[0]) | 3'b100;
    for (int i = 0; i < 3; ++i) begin
      late_p = 2'(i);
      late_v = 3'b000;
      late_v[late_p+:3] = late_val;
      `checkh(late_v, 3'(late_val << i));
      late_mem[1] = 3'b000;
      late_mem[1][late_p+:3] = late_val;
      `checkh(late_mem[1], 3'(late_val << i));
    end
  end
  // Adjacent continuous assignments of part-selects of one vector, one partly below it at a
  // position known once the function is inlined
  function automatic int gate_neg();
    return -1;
  endfunction
  logic [7:0] gate_v;
  logic [2:0] gate_a;
  logic [5:0] gate_b;
  assign gate_v[7:2] = gate_b;
  assign gate_v[gate_neg()+:3] = gate_a;
  initial begin
    gate_a = 3'b101;
    gate_b = 6'b110011;
    #1;
    `checkh(gate_v, 8'b1100_1110);
  end
  // A random element index evaluated once, though the part-select of the element written is
  // wholly out of range, also as the argument of a function
  int drop_seed;
  int unsigned drop_first;
  int unsigned drop_second;
  int unsigned drop_third;
  bit [3:0][3:0] drop_a;
  int drop_ids[$];
  function automatic int drop_id(int id, int value);
    drop_ids.push_back(id);
    return value;
  endfunction
  initial begin
    drop_seed = pos[0];
    void'($urandom(drop_seed));
    drop_first = $urandom;
    drop_second = $urandom;
    drop_third = $urandom;
    drop_seed = pos[0];
    void'($urandom(drop_seed));
    drop_a = '0;
    // verilator lint_off SELRANGE
    drop_a[$urandom%4][10+:3] = 3'b111;
    // verilator lint_on SELRANGE
    `checkh(drop_a, 16'h0);
    `checkh($urandom, drop_second);
    drop_seed = pos[0];
    void'($urandom(drop_seed));
    // verilator lint_off SELRANGE
    drop_a[drop_id(1, $urandom % 4)][10+:3] = 3'b111;
    drop_a[drop_id(2, $urandom % 4)][10+:3] <= 3'b111;
    // verilator lint_on SELRANGE
    `checkh(drop_a, 16'h0);
    `checkh(drop_ids.size(), 2);
    `checkh($urandom, drop_third);
    if (drop_first == drop_second) $write("");
  end
  // Part-selects wider than a vector of a negative descending range, at variable and constant
  // positions, by blocking and nonblocking assignments
  int wide_k;
  bit [-83:-115] wide_v1;
  bit [-83:-115] wide_v2;
  bit [-83:-115] wide_v3;
  bit [-83:-115] wide_v4;
  initial begin
    wide_k = -91 - pos[0];
    wide_v1 = '1;
    wide_v2 = '1;
    wide_v3 = '1;
    wide_v4 = '1;
    // verilator lint_off SELRANGE
    wide_v1[wide_k+:70] <= 70'h0;
    wide_v2[wide_k-:70] = 70'h0;
    wide_v3[-90+:70] <= 70'h0;
    wide_v4[-90-:70] = 70'h0;
    // verilator lint_on SELRANGE
    #1;
    `checkh(wide_v1, 33'h0_0000_7fff);
    `checkh(wide_v2, 33'h1_ffff_0000);
    `checkh(wide_v3, 33'h0_01ff_ffff);
    `checkh(wide_v4, 33'h1_fc00_0000);
  end
  // A signed position whose arithmetic wraps is not known to be in range
  initial begin
    bit [3:0] wrap_u;
    bit [7:0] wrap_v;
    wrap_u = 4'(pos[0]);
    wrap_v = 8'h00;
    // verilator lint_off WIDTHEXPAND
    wrap_v[4'sd7+$signed(wrap_u[2:0])+:3] = 3'b111;
    // verilator lint_on WIDTHEXPAND
    `checkh(wrap_v, 8'h00);
  end
  // A position evaluated once, though a random one can be read again
  int once_seed;
  int once_p;
  bit [7:0] once_v;
  initial begin
    once_seed = pos[0];
    void'($urandom(once_seed));
    once_p = int'($urandom % 6);
    once_seed = pos[0];
    void'($urandom(once_seed));
    once_v = 0;
    once_v[(int'($urandom % 6)+2)-:3] = 3'b111;
    `checkh(once_v, 8'(7 << once_p));
  end
  class part_c;
    bit [7:0] m;
    task automatic set(int k);
      m <= 8'h80;
      m[k-:3] <= 3'b011;
    endtask
  endclass

  initial begin
    foreach (pos[n]) void'($value$plusargs($sformatf("pos%0d=%%d", n), pos[n]));

    begin
      // Test: bit and part-select writes out of range are ignored, reads give zero; a
      // part-select at -1 writes its bit 0 only
      bit [7:0] v;
      foreach (pos[n]) begin
        v = 8'h5a;
        v[pos[n]] = 1'b1;
        `checkh(v, 8'h5a);
        v[pos[n]+:2] = 2'b11;
        `checkh(v, pos[n] == -1 ? 8'h5b : 8'h5a);
        `checkh(v[pos[n]], 1'b0);
      end
    end

    begin
      // Test: non-zero low bound and ascending range
      bit [15:8] hi;
      // verilator lint_off ASCRANGE
      bit [0:7] asc;
      // verilator lint_on ASCRANGE
      foreach (pos[n]) begin
        if (pos[n] >= 8 && pos[n] <= 15) continue;
        hi = 8'h5a;
        asc = 8'h5a;
        hi[pos[n]] = 1'b1;
        asc[pos[n]] = 1'b1;
        `checkh(hi, 8'h5a);
        `checkh(asc, 8'h5a);
      end
    end

    begin
      // Test: wide vector
      bit [94:0] w;
      int far;
      far = pos[0] + 200;
      w = {95{1'b1}} >> 1;
      w[far] = 1'b0;
      `checkh(w, {95{1'b1}} >> 1);
      `checkh(w[far], 1'b0);
    end

    begin
      // Test: constant positions out of range, including a 32-bit unsigned one with bit 31 set,
      // which is a negative integer
      bit [7:0] v;
      v = 8'h5a;
      // verilator lint_off SELRANGE
      v[9] = 1'b1;
      v[32'h8000_0000] = 1'b1;
      `checkh(v[9], 1'b0);
      `checkh(v[32'h8000_0000], 1'b0);
      // verilator lint_on SELRANGE
      `checkh(v, 8'h5a);
    end

    begin
      // Test: in-range positions still reach their bits
      bit [7:0] v;
      int k;
      k = pos[0] - 6;
      v = 8'h00;
      v[k] = 1'b1;
      v[k+1+:2] = 2'b11;
      `checkh(v, 8'h38);
      `checkh(v[k], 1'b1);
      `checkh(v[pos[1] & 7], 1'b0);
    end

    begin
      // Test: masked positions, including through another array, reach their bit
      bit [7:0] v;
      int fixed_pos[6];
      foreach (fixed_pos[n]) fixed_pos[n] = pos[n];
      foreach (fixed_pos[n]) begin
        v = 8'h00;
        v[pos[n] & 7] = 1'b1;
        `checkh(v[pos[n] & 7], 1'b1);
        v[fixed_pos[n] & 7] = 1'b0;
        `checkh(v[fixed_pos[n] & 7], 1'b0);
      end
    end

    begin
      // Test: positions bounded by their expression reach their bits
      bit [23:0] v;
      bit [2:0] lane;
      bit [4:0] a;
      bit [4:0] b;
      bit choose;
      longint far;
      lane = 3'(pos[0] - 2);
      a = 5'(pos[0] & 3);
      b = 5'(pos[1] & 3);
      choose = pos[0] > pos[1];
      far = longint'(pos[0]) << 40;
      v = '0;
      v[lane*3+:3] = 3'b101;
      v[lane*2+:2] = 2'b11;
      v[(choose ? a : b) + 5'd1] = 1'b1;
      v[int'(a)] = 1'b1;
      // verilator lint_off WIDTHTRUNC
      v[far] = 1'b1;
      // verilator lint_on WIDTHTRUNC
      `checkh(v, 24'ha0c00a);
    end

    begin
      // Test: positions computed from the index do not wrap into the vector, while a 32-bit
      // unsigned index is an integer, so 32'hffff_fffe selects bit -2
      bit [-1:-8] neg;
      bit [1:0][7:0] lanes;
      int unsigned u;
      int unsigned row;
      bit [64:0] wide;
      u = 32'hffff_fff5 + pos[0];
      row = 32'h1fff_fff7 + pos[0];
      wide = 65'h0_ffff_fff7 + 65'(pos[0]);
      neg = 8'h40;
      lanes = 16'h00a5;
      `checkh(neg[int'(u)], 1'b1);
      `checkh(neg[u], 1'b1);
      `checkh(lanes[row], 8'h00);
      `checkh(lanes[wide], 8'h00);
      neg[u] = 1'b0;
      lanes[row] = 8'hff;
      lanes[wide] = 8'hff;
      `checkh(neg, 8'h00);
      `checkh(lanes, 16'h00a5);
    end

    begin
      // Test: literal positions do not wrap into the vector either
      bit [-1:-8] neg;
      bit [1:0][7:0] lanes;
      neg = 8'h40;
      lanes = 16'h00a5;
      `checkh(neg[32'hffff_fffe], 1'b1);
      neg[32'hffff_fffe] = 1'b0;
      `checkh(neg, 8'h00);
      // verilator lint_off SELRANGE
      `checkh(lanes[32'h2000_0000], 8'h00);
      lanes[32'h2000_0000] = 8'hff;
      // verilator lint_on SELRANGE
      `checkh(lanes, 16'h00a5);
      // verilator lint_off SELRANGE
      `checkh(lanes[32'shdfff_ffff], 8'h00);
      `checkh(lanes[2'd2], 8'h00);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: wide literal and fixed slice positions do not wrap into the vector
      bit [1:0][7:0] lanes;
      lanes = 16'(pos[0] * 16'h0a0b + 16'h0081);
      `checkh(lanes[65'h1], 8'h5a);
      `checkh(lanes[1:1], 8'h5a);
      // verilator lint_off SELRANGE
      `checkh(lanes[65'h1_0000_0000], 8'h00);
      `checkh(lanes[32'h2000_0000:32'h2000_0000], 8'h00);
      lanes[65'h1_0000_0000] = 8'hff;
      lanes[32'h2000_0000:32'h2000_0000] = 8'hff;
      // verilator lint_on SELRANGE
      `checkh(lanes, 16'h5ae4);
    end

    begin
      // Test: an index expression wraps at its own width before it is rebased
      bit [7:-8] v;
      bit [15:8] w;
      int unsigned u;
      int unsigned usaved;
      int k;
      int saved;
      v = 16'h0100 << (pos[0] - 9);
      w = 8'(pos[0] - 8);
      u = 32'hffff_fff6 + pos[0];
      usaved = u + 32'd1;
      `checkh(v[usaved], 1'b1);
      `checkh(v[u + 32'd1], 1'b1);
      `checkh(v[u + 32'd2], 1'b0);
      k = 32'sh8000_0000 + pos[0] - 9;
      saved = k + 32'sh8000_0008;
      `checkh(w[saved+:2], 2'b01);
      `checkh(w[(k + 32'sh8000_0008)+:2], 2'b01);
      `checkh(w[(k + 32'sh8000_0008)+:1], 1'b1);
    end

    begin
      // Test: a range at the most negative integer selects by offset from it
      bit [32'sh8000_0007:32'sh8000_0000] v;
      int k;
      v = 8'(pos[0] - 7);
      k = 32'sh8000_0001 + pos[0] - 9;
      `checkh(v[32'sh8000_0001], 1'b1);
      `checkh(v[k], 1'b1);
      `checkh(v[k+:2], 2'b01);
      `checkh(v[32'sh8000_0007], 1'b0);
    end

    begin
      // Test: a literal index wider than 32 bits is its full value
      bit [7:-8] v;
      v = 16'h0100 << (pos[0] - 9);
      // verilator lint_off WIDTH
      `checkh(v[64'shffff_ffff_ffff_fffe+:2], 2'b00);
      `checkh(v[64'shffff_ffff_ffff_ffff+:2], 2'b10);
      `checkh(v[40'shff_ffff_fffa+:2], 2'b00);
      `checkh(v[40'shff_ffff_ffff], 1'b0);
      `checkh(v[40'sh00_0000_0000], 1'b1);
      `checkh(v[64'sh0 : 64'shffff_ffff_ffff_fffd], 4'b1000);
      `checkh(v[1 : -64'sd1], 3'b010);
      // verilator lint_off SELRANGE
      `checkh(v[33'h1_0000_0000], 1'b0);
      `checkh(v[64'h1_0000_0003 : 64'h1_0000_0000], 4'h0);
      `checkh(v[64'h1_0000_0000 : 64'h1_0000_0003], 4'h0);
      `checkh(v[-64'sd9 : -64'sd12], 4'h0);
      `checkh(v[64'sh7fff_ffff_ffff_ffff : 64'sh7fff_ffff_ffff_fffc], 4'h0);
      `checkh(v[64'sh8000_0000_0000_0003 : 64'sh8000_0000_0000_0000], 4'h0);
      // verilator lint_on SELRANGE
      // verilator lint_on WIDTH
    end

    begin
      // Test: the same for a [msb:lsb] select of a packed array, a packed structure, and written
      bit [1:0][7:0] lanes;
      struct packed {
        bit [7:0] hi;
        bit [7:0] lo;
      } st;
      bit [7:-8] v;
      // verilator lint_off ASCRANGE
      bit [0:7] a;
      // verilator lint_on ASCRANGE
      lanes = 16'h0201 << (pos[0] - 9);
      st = lanes;
      a = lanes[0];
      // verilator lint_off WIDTH
      // verilator lint_off SELRANGE
      `checkh(lanes[64'sh1 : 64'sh0], 16'h0201);
      `checkh(lanes[64'h1_0000_0001 : 64'h1_0000_0000], 16'h0);
      `checkh(lanes[64'sh7fff_ffff_ffff_ffff : 64'sh7fff_ffff_ffff_fffe], 16'h0);
      `checkh(lanes[64'sh8000_0000_0000_0001 : 64'sh8000_0000_0000_0000], 16'h0);
      `checkh(st[64'h1_0000_0003 : 64'h1_0000_0000], 4'h0);
      `checkh(st[64'sh7fff_ffff_ffff_ffff : 64'sh7fff_ffff_ffff_fffc], 4'h0);
      `checkh(st[64'sh8000_0000_0000_0003 : 64'sh8000_0000_0000_0000], 4'h0);
      `checkh(a[64'sh0 : 64'shffff_ffff_ffff_fffe], 3'b000);
      `checkh(a[64'sh7fff_ffff_ffff_fffc : 64'sh7fff_ffff_ffff_ffff], 4'h0);
      `checkh(a[64'sh8000_0000_0000_0000 : 64'sh8000_0000_0000_0003], 4'h0);
      v = '0;
      v[64'h1_0000_0003 : 64'h1_0000_0000] = 4'hf;
      v[1 : -64'sd1] = 3'b111;
      v[64'sh7fff_ffff_ffff_ffff : 64'sh7fff_ffff_ffff_fffc] = 4'hf;
      v[64'sh8000_0000_0000_0003 : 64'sh8000_0000_0000_0000] = 4'hf;
      a[64'sh7fff_ffff_ffff_fffc : 64'sh7fff_ffff_ffff_ffff] = 4'hf;
      // verilator lint_on SELRANGE
      // verilator lint_on WIDTH
      `checkh(v, 16'h0380);
      `checkh(a, 8'h01);
    end

    begin
      // Test: a bit of a packed array element out of range is out of range, read or written
      bit [1:0][7:0] lanes;
      lanes = 16'h0001 << (pos[0] - 9);
      // verilator lint_off SELRANGE
      `checkh(lanes[32'd536870911][1], 1'b0);
      lanes = '0;
      lanes[32'd536870911][1] = 1'b1;
      // verilator lint_on SELRANGE
      `checkh(lanes, 16'h0000);
    end

    begin
      // Test: a part-select written through an element at a wide index out of range is not
      // written, even where it starts below the element
      bit [1:0][7:0] lanes;
      longint k;
      int j;
      k = 64'sh7fff_ffff + 64'(pos[0]) - 7;
      j = pos[0] - 9;
      lanes = '0;
      lanes[k][j-:2] = 2'b11;
      lanes[-k][j+:2] = 2'b11;
      `checkh(lanes, 16'h0000);
    end

    begin
      // Test: the index of a write to a bit out of range of its element is evaluated
      bit [2:0][2:0] lanes;
      lanes = '0;
      calls = 0;
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      lanes[pick()][-1] = 1'b0;
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
      `checkh(calls, 1);
      `checkh(lanes, 9'h000);
    end

    begin
      // Test: so is one at a variable position
      bit [1:0][7:0] lanes;
      int k;
      int j;
      k = 32'h2000_0000 + pos[0] - 9;
      j = pos[0] - 8;
      lanes = 16'h0001 << (pos[0] - 9);
      `checkh(lanes[k][j], 1'b0);
      lanes = '0;
      lanes[k][j] = 1'b1;
      `checkh(lanes, 16'h0000);
    end

    begin
      // Test: bits of a packed array element above it are out of range, not the next element
      bit [102:96][2:0] lanes;
      int k;
      k = 96 + pos[0] - 9;
      lanes = '1;
      // verilator lint_off SELRANGE
      `checkh(lanes[k][3-:1], 1'b0);
      `checkh(lanes[k][4-:2], 2'b00);
      // verilator lint_on SELRANGE
`ifdef X_ONE
      begin
        logic [3:0][1:0] lanes4;
        int j;
        j = pos[0] - 8;
        lanes4 = '0;
        // verilator lint_off SELRANGE
        `checkh(lanes4[k - 96][j+:3], 3'b110);
        // verilator lint_on SELRANGE
      end
`endif
    end

    begin
      // Test: a part-select of a packed array element partly below it reads its bits in range
      bit [2:0][3:0] lanes;
      int k;
      int j;
      k = pos[0] - 8;
      j = pos[0] - 10;
      lanes = 12'h521 << (pos[0] - 9);
      // verilator lint_off SELRANGE
      `checkh(lanes[k][-1+:2], 2'b00);
      `checkh(lanes[k + 1][-1+:2], 2'b10);
      `checkh(lanes[k][j+:2], 2'b00);
      `checkh(lanes[k + 1][j+:2], 2'b10);
      `checkh(lanes[k + 1][j-:1], 1'b0);
`ifdef X_ONE
      begin
        logic [2:0][3:0] lanes4;
        lanes4 = 12'h521 << (pos[0] - 9);
        `checkh(lanes4[k][-1+:2], 2'b01);
        `checkh(lanes4[k + 1][-1+:2], 2'b11);
        `checkh(lanes4[k][j+:2], 2'b01);
        `checkh(lanes4[k + 1][j+:2], 2'b11);
      end
`endif
      // verilator lint_on SELRANGE
    end

    begin
      // Test: so is the index of a read or write past the end of its element
      bit [2:0][2:0] lanes;
      lanes = 9'h1c7;
      calls = 0;
      // verilator lint_off SELRANGE
      `checkh(lanes[pick()][3], 1'b0);
      lanes[pick()][3] = 1'b0;
      // verilator lint_on SELRANGE
      `checkh(calls, 2);
      `checkh(lanes, 9'h1c7);
    end

    begin
      // Test: a selection wider than a 2-state vector, wholly below it, reads zeros
      // verilator lint_off ASCRANGE
      bit [0:30] v;
      // verilator lint_on ASCRANGE
      bit [37:0] i;
      v = 31'h209b_8d25;
      i = 38'(pos[5] * 33);
      // verilator lint_off SELRANGE
      `checkh(v[$signed(i)-:64], 64'h0);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: a read out of range of the element a queue method returns still pops it
      bit [7:0] popped[$];
      bit got1;
      bit [3:0] got4;
      int at;
      at = pos[0] - 1;
      repeat (3) popped.push_back(8'h5a);
      // verilator lint_off SELRANGE
      got1 = popped.pop_front()[8];
      `checkh(got1, 1'b0);
      got1 = popped.pop_front()[at];
      `checkh(got1, 1'b0);
      got4 = popped.pop_front()[at+:4];
      `checkh(got4, 4'h0);
      // verilator lint_on SELRANGE
      `checkh(popped.size(), 0);
    end

    begin
      // Test: so does one of a 4-state element narrower than the selection
      logic [2:0] narrow[$];
      logic [3:0] got4;
      narrow.push_back(3'h5);
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      got4 = narrow.pop_front()[6-:4];
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
      `checkh(narrow.size(), 0);
    end

    begin
      // Test: a lane of a packed slice partly below the vector is read
      typedef bit [1:0][3:0] lanes_t;
      lanes_t lanes;
      lanes_t lanes_q[$];
      bit [3:0] got;
      lanes = 8'ha5;
      lanes_q.push_back(8'ha5);
      // verilator lint_off SELRANGE
      got = lanes[0:-1][0];
      `checkh(got, 4'h5);
      got = lanes_q.pop_back()[0:-1][0];
      `checkh(got, 4'h5);
      // verilator lint_on SELRANGE
      `checkh(lanes_q.size(), 0);
    end

    begin
      // Test: a lane outside a packed slice partly below the vector reads zero
      typedef bit [1:0][3:0] lanes_t;
      lanes_t lanes;
      lanes_t lanes_q[$];
      int j;
      bit [3:0] got;
      lanes = 8'ha5;
      lanes_q.push_back(8'ha5);
      lanes_q.push_back(8'ha5);
      j = pos[0] - 8;
      // verilator lint_off SELRANGE
      got = lanes[0:-1][j];
      `checkh(got, 4'h0);
      got = lanes_q.pop_back()[0:-1][j];
      `checkh(got, 4'h0);
      // Test: and one inside it reads its lane
      j = pos[0] - 9;
      got = lanes[0:-1][j];
      `checkh(got, 4'h5);
      got = lanes_q.pop_back()[0:-1][j];
      `checkh(got, 4'h5);
      // verilator lint_on SELRANGE
      `checkh(lanes_q.size(), 0);
    end

    begin
      // Test: an element out of range of an unpacked array of packed elements reads zero
      typedef bit [1:0][3:0] lanes_t;
      typedef lanes_t payload_t[0:2];
      payload_t payload;
      payload_t payload_q[$];
      bit [1:0] at;
      bit [3:0] got;
      payload = '{8'ha5, 8'hb6, 8'hc7};
      payload_q.push_back(payload);
      at = 2'(pos[0] - 6);
      got = payload[at][0];
      `checkh(got, 4'h0);
      got = payload_q.pop_front()[at][0];
      `checkh(got, 4'h0);
      `checkh(payload_q.size(), 0);
    end

    begin
      // Test: a lane of a packed struct member at a wide index folded late is read
      typedef bit [14:0][3:0] lanes_t;
      typedef struct packed {
        bit pad;
        lanes_t f;
      } wrap_t;
      wrap_t w;
      w = '{1'b1, 60'h931_06db_f7c8_9df3};
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      `checkh(w.f[40'((-32'sd1))][3-:1], 1'b0);
      `checkh(w.f[40'((32'sd2))], 4'hd);
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
    end

    begin
      // Test: an element out of range of an unpacked popped value is read, once popped
      typedef bit [7:0] bytes_t[0:2];
      bytes_t bytes_q[$];
      bytes_t bytes;
      int at;
      bit got;
      bytes = '{8'h81, 8'h42, 8'h24};
      bytes_q.push_back(bytes);
      at = pos[0] - 6;
      got = bytes_q.pop_front()[at][0];
      `checkh(got, 1'b0);
      `checkh(bytes_q.size(), 0);
    end

    begin
      // Test: positions with nested guarded selects in a continuous assignment and an event
      // control
      int events;
      nest_v = 32'hacab_1a6b ^ 32'(pos[0] - 9);
      nest_k = pos[0] - 7;
      nest_j = pos[0] - 5;
      #1;
      `checkh(nest_y, 4'ha);
      `checkh(nest_p, 3'b010);
      events = nest_events;
      nest_v[16] = ~nest_v[16];
      #1;
      `checkh(nest_events, events + 1);
      `checkh(nest_y, 4'h0);
    end

    begin
      // Test: a constant 4-state part-select extending above the value reads its bits in range
      logic [8:0] v;
      logic [16:0] got;
      v = 9'h109 ^ 9'(pos[0] - 9);
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      got = v[3'sd0+:17];
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
      `checkh(got[8:0], 9'h109);
    end

    begin
      // Test: a part-select of a member lane out of range of a popped 4-state element pops once
      typedef logic [2:1][3:0] lanes_t;
      typedef struct packed {
        bit pad;
        lanes_t f;
      } wrap_t;
      wrap_t q[$][0:2];
      wrap_t a[0:2];
      logic [4:0] got;
      int u;
      foreach (a[k]) a[k] = '{1'b1, 8'h8a};
      q.push_back(a);
      u = pos[0] - 8;
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      got = q.pop_front()[u].f[$signed(3'sd3)][5-:5];
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
      `checkh(q.size(), 0);
    end

    begin
      // Test: an ascending vector at the integer limit, at a position folded far below it
      // verilator lint_off ASCRANGE
      bit [2147483632:2147483647] v;
      // verilator lint_on ASCRANGE
      bit signed [0:0] i;
      v = 16'h3499 ^ 16'(pos[0] - 9);
      i = 1'(pos[0] - 9);
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      `checkh(v[(i<<3)+:7], 7'h0);
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
    end

    begin
      // Test: a lane of a popped value at a random index draws the index once
      typedef bit [3:0][7:0] lanes_t;
      lanes_t q[$];
      int unsigned n;
      int unsigned seed;
      int unsigned draw1;
      int unsigned draw2;
      bit [7:0] got;
      n = pos[0] - 5;
      seed = 123;
      do begin
        ++seed;
        void'($urandom(seed));
        draw1 = $urandom();
        draw2 = $urandom();
      end while (draw1 % n == draw2 % n);
      q.push_back(32'h4433_2211);
      void'($urandom(seed));
      got = q.pop_front()[$urandom() % n];
      `checkh(got, 8'(32'h4433_2211 >> (8 * (draw1 % n))));
      `checkh($urandom(), draw2);
      `checkh(q.size(), 0);
    end

    begin
      // Test: a select far above the value next to one in range reads only the one in range
      bit [15:0] v;
      bit [7:0] got;
      v = 16'h5a3c ^ 16'(pos[0] - 9);
      // verilator lint_off SELRANGE
      got = {v[6:3], v[32'h4000_0000+:4]};
      // verilator lint_on SELRANGE
      `checkh(got, 8'h70);
    end

    begin
      // Test: a write far above the value next to one in range writes only the one in range
      bit [15:0] v;
      bit [3:0] a;
      bit [3:0] b;
      a = 4'hf ^ 4'(pos[0] - 9);
      b = 4'h0 ^ 4'(pos[0] - 9);
      v = 16'h0;
      // verilator lint_off SELRANGE
      v[32'h4000_0000+:4] = a;
      // verilator lint_on SELRANGE
      v[6:3] = b;
      `checkh(v, 16'h0);
    end

    begin
      // Test: a select far above a concatenation reads none of its bits
      bit [7:0] a;
      bit [3:0] b;
      bit [7:0] got;
      a = 8'ha5 ^ 8'(pos[0] - 9);
      b = 4'h3 ^ 4'(pos[0] - 9);
      // verilator lint_off SELRANGE
      got = {a, b}[32'h4000_0000+:8];
      // verilator lint_on SELRANGE
      `checkh(got, 8'h0);
    end

    begin
      // Test: a part-select of a wide vector partly above it reads its bits in range
      bit [94:0] v;
      bit [6:0] got;
      int k;
      v = {7'h7f, 88'd0} | 95'h5aef0c8d_d70a4497_1234567;
      k = pos[0] + 85;
      // verilator lint_off SELRANGE
      got = v[k+:7];
      // verilator lint_on SELRANGE
      `checkh(got, 7'h01);
    end

    begin
      // Test: a select above a replication, a negation or an extension reads no bit of it
      bit [7:0] a;
      bit [3:0] n;
      bit got;
      bit [3:0] got4;
      int k;
      a = 8'h01 ^ 8'(pos[0] - 9);
      n = 4'h5 ^ 4'(pos[0] - 9);
      k = pos[0] + 7;
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      got = {2{a}}[16];
      `checkh(got, 1'b0);
      got = {2{a}}[32'h4000_0000];
      `checkh(got, 1'b0);
      got = {2{a}}[k];
      `checkh(got, 1'b0);
      got = {~a}[9];
      `checkh(got, 1'b0);
      got = {~a}[k - 7];
      `checkh(got, 1'b0);
      got = {a ^ 8'hff}[k];
      `checkh(got, 1'b0);
      got = {a | 8'h00}[32'h4000_0000];
      `checkh(got, 1'b0);
      got4 = {16'(n)}[18+:4];
      `checkh(got4, 4'h0);
      got4 = {16'(n)}[32'h4000_0000+:4];
      `checkh(got4, 4'h0);
      a = 8'hc1 ^ 8'(pos[0] - 9);
      got4 = {2{a}}[14+:4];
      `checkh(got4, 4'h3);
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
    end

    begin
      // Test: a lane window of a slice past a popped value reads its lanes in range, popped once
      typedef bit [1:0][3:0] lanes_t;
      lanes_t q[$];
      int j;
      bit [7:0] got8;
      bit [3:0] got4;
      for (int k = 0; k < 4; ++k) q.push_back(8'ha5);
      j = pos[0] - 8;
      // verilator lint_off SELRANGE
      // verilator lint_off WIDTH
      got8 = q.pop_back()[1:-1][j+:2];
      `checkh(got8, 8'h0a);
      got4 = q.pop_back()[1:-1][j];
      `checkh(got4, 4'ha);
      j = pos[0] - 9;
      got8 = q.pop_back()[1:-1][j+:2];
      `checkh(got8, 8'ha5);
      got4 = q.pop_back()[1:-1][j];
      `checkh(got4, 4'h5);
      // verilator lint_on WIDTH
      // verilator lint_on SELRANGE
      `checkh(q.size(), 0);
    end

    begin
      // Test: lanes of a slice past both ends of a packed array read the lanes in range
      typedef bit [3:0][3:0] lanes_t;
      lanes_t a;
      lanes_t q[$];
      int k;
      bit [11:0] got;
      a = 16'h1234 ^ 16'(pos[0] - 9);
      for (int n = 0; n < 2; ++n) q.push_back(a);
      // verilator lint_off SELRANGE
      got = a[5:-2][0-:3];
      `checkh(got, 12'h400);
      k = pos[0] - 9;
      got = a[5:-2][k-:3];
      `checkh(got, 12'h400);
      k = pos[0] - 8;
      got = a[5:-2][k-:3];
      `checkh(got, 12'h340);
      k = pos[0] - 4;
      got = a[5:-2][k-:3];
      `checkh(got, 12'h001);
      k = pos[0] - 10;
      got = q.pop_back()[5:-2][k+:3];
      `checkh(got, 12'h340);
      k = pos[0] - 9;
      got = q.pop_back()[5:-2][k-:3];
      `checkh(got, 12'h400);
      // verilator lint_on SELRANGE
      `checkh(q.size(), 0);
    end

    begin
      // Test: a constant part-select partly below a constant reads its bits in range
      localparam bit [7:0] P = 8'ha5;
      bit [1:0] got;
      // verilator lint_off SELRANGE
      got = P[0-:2];
      // verilator lint_on SELRANGE
      `checkh(got, 2'b10);
    end

    begin
      // Test: a part-select wider than its value reads the bits of the value it overlaps
      bit [31:0] w;
      bit [63:0] got;
      int k;
      w = 32'h8000_0001 ^ 32'(pos[0] - 9);
      k = pos[0] - 9;
      // verilator lint_off SELRANGE
      got = w[k-:64];
      `checkh(got, 64'h8000_0000_0000_0000);
      k = pos[0] + 22;
      got = w[k-:64];
      `checkh(got, 64'h8000_0001_0000_0000);
      k = pos[0] + 31;
      got = w[k-:64];
      `checkh(got, 64'h0040_0000_0080_0000);
      k = pos[0] + 55;
      got = w[k-:64];
      `checkh(got, 64'h4000_0000);
      k = pos[0] + 86;
      got = w[k-:64];
      `checkh(got, 64'h0);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: a lane window of a slice ending below the top of a packed array reads only the
      // lanes of the slice
      typedef bit [2:0][3:0] lanes_t;
      lanes_t p;
      lanes_t q[$];
      int j;
      bit [7:0] got;
      p = 12'h3a5 ^ 12'(pos[0] - 9);
      for (int k = 0; k < 2; ++k) q.push_back(p);
      j = pos[0] - 8;
      // verilator lint_off SELRANGE
      got = p[1:-1][j+:2];
      `checkh(got, 8'h0a);
      got = q.pop_back()[1:-1][j+:2];
      `checkh(got, 8'h0a);
      j = pos[0] - 9;
      got = p[1:-1][j+:2];
      `checkh(got, 8'ha5);
      got = q.pop_back()[1:-1][j+:2];
      `checkh(got, 8'ha5);
      // verilator lint_on SELRANGE
      `checkh(q.size(), 0);
    end

    begin
      // Test: a bit of a part-select of a packed union at a position computed signed
      union packed {
        logic [31:0][7:0] idx;
        struct packed {
          logic [15:0] z, y, x;
          logic [25:0][7:0] r;
        } nam;
      } g;
      logic got;
      g = 256'h12346789_abcdef12_3456789a_bcdef123_456789ab_cdef1234_56789abc_def12345;
      for (int k = 0; k < 15; ++k) begin
        got = g[255:255-14][k+pos[0]-9];
        `checkh(got, g[241+k]);
      end
    end

    begin
      // Test: a part-select wider than its value pops its value and its index once
      bit [7:0] data_q[$];
      int index_q[$];
      bit [11:0] got;
      data_q.push_back(8'ha5);
      data_q.push_back(8'h3c);
      index_q.push_back(pos[0] - 9);
      index_q.push_back(pos[0] - 9);
      index_q.push_back(pos[0] - 2);
      // verilator lint_off SELRANGE
      got = data_q.pop_front()[index_q.pop_front()+:12];
      // verilator lint_on SELRANGE
      `checkh(got, 12'h0a5);
      `checkh(data_q.size(), 1);
      `checkh(index_q.size(), 2);
    end

    begin
      // Test: a part-select wider than its value evaluates its position once
      bit [31:0] w;
      bit [63:0] got;
      bit [7:0] a, b, c;
      int i, j, k;
      draws = 0;
      w = 32'h8000_0001 ^ 32'(pos[0] - 9);
      // verilator lint_off SELRANGE
      got = w[next_pos(pos[0] + 22)-:64];
      `checkh(got, 64'h8000_0001_0000_0000);
      `checkh(draws, 1);
      got = w[$urandom_range(pos[0] + 22, pos[0] + 22)-:64];
      `checkh(got, 64'h8000_0001_0000_0000);
      a = 8'h12;
      b = 8'h34;
      c = 8'h56;
      i = pos[0] - 8;
      j = pos[0] - 7;
      k = pos[0] - 6;
      // A position of several part-selects, each guarded
      got = w[(a[i+:3] + b[j+:3] + c[k+:3] + a[j+:2] + b[k+:2] + c[i+:2])-:64];
      // verilator lint_on SELRANGE
      `checkh(got, 64'h0400_0000_0000_0000);
    end

    begin
      // Test: lane windows of slices of wide queued packed arrays past their bottom
      typedef bit [3:0][31:0] lanes_t;
      lanes_t q[$];
      int j;
      bit [95:0] got96;
      bit [63:0] got64;
      for (int k = 0; k < 2; ++k) q.push_back(128'h4444_4444_3333_3333_2222_2222_1111_1111);
      j = pos[0] - 9;
      // verilator lint_off SELRANGE
      got96 = q.pop_back()[1:-1][j+:3];
      `checkh(got96, 96'h0000_0000_2222_2222_1111_1111);
      j = pos[0] - 7;
      got64 = q.pop_back()[2:-1][j+:2];
      `checkh(got64, 64'h0000_0000_3333_3333);
      // verilator lint_on SELRANGE
      `checkh(q.size(), 0);
    end

    begin
      // Test: a select of a constant all X draws its random position once
      localparam logic [7:0] X4 = 'x;
      logic got;
      int unsigned n;
      int unsigned seed;
      int unsigned draw1;
      int unsigned draw2;
      n = pos[0] - 1;
      seed = 123;
      do begin
        ++seed;
        void'($urandom(seed));
        draw1 = $urandom();
        draw2 = $urandom();
      end while (draw1 == draw2);
      void'($urandom(seed));
      got = X4[$urandom()%n];
      `checkh($urandom(), draw2);
    end

`ifdef X_ONE
    begin
      // Test: a bit of the negation of a 4-state value reads X out of range
      logic [7:0] a;
      logic got;
      int k;
      a = 8'hfc ^ 8'(pos[0] - 9);
      k = pos[0];
      // verilator lint_off SELRANGE
      got = {~a}[k];
      `checkh(got, 1'b1);
      // verilator lint_on SELRANGE
      k = pos[0] - 8;
      got = {~a}[k];
      `checkh(got, 1'b1);
    end
`endif

    begin
      // Test: a negative narrow signed literal selects no bit
      bit [15:0] v;
      logic [15:0] l;
      v = 16'h1234 ^ 16'(pos[0] - 9);
      l = 16'h1234 ^ 16'(pos[0] - 9);
      // verilator lint_off SELRANGE
      `checkh(v[-3'sd1], 1'b0);
      v[-3'sd1] = 1'b1;
      l[-3'sd1] = 1'b1;
      v[-3'sd2+:2] = 2'b11;
      // verilator lint_on SELRANGE
      `checkh(v, 16'h1234);
      `checkh(l, 16'h1234);
    end

    begin
      // Test: a narrow signed literal in range selects its bit
      bit [3:-4] v;
      v = 8'(pos[0] + 25);
      `checkh(v[32'sd1], 1'b1);
      `checkh(v[3'sd1], 1'b1);
      `checkh(v[3'sb100], 1'b0);
      `checkh(v[-3'sd3], 1'b1);
      `checkh(v[2'd3], 1'b0);
    end

    begin
      // Test: signed indices select by value in ascending ranges and part-selects
      // verilator lint_off ASCRANGE
      bit [0:7] asc;
      // verilator lint_on ASCRANGE
      bit [7:0] v;
      bit [1:0][7:0] lanes;
      logic signed [3:0] s;
      logic signed [2:0] t;
      int unsigned u;
      asc = 8'h5a;
      v = 8'h5a;
      lanes = 16'h00a5;
      s = 4'(pos[5]);
      `checkh(asc[s], 1'b0);
      asc[s] = 1'b1;
      `checkh(asc, 8'h5a);
      s = 4'(pos[0] - 8);
      `checkh(asc[s], 1'b1);
      t = 3'(pos[5] - 3);
      `checkh(v[t+:2], 2'b00);
      `checkh(v[t-:2], 2'b00);
      v[t+:2] = 2'b11;
      `checkh(v, 8'h5a);
      u = 32'h1fff_fff7 + pos[0];
      `checkh(lanes[u+:1], 8'h00);
      `checkh(v[u-:2], 2'b00);
      t = 3'(pos[5] - 3);
      `checkh(asc[t+:2], 2'b00);
      `checkh(lanes[t+:1], 8'h00);
      t = 3'(pos[0] - 8);
      `checkh(asc[t+:2], 2'b10);
      `checkh(lanes[t+:1], 8'h00);
    end

    begin
      // Test: a negative narrow signed index selects no bit
      bit [7:0] v;
      logic signed [2:0] s;
      s = 3'(pos[5]);
      v = 8'h5a;
      v[s] = 1'b1;
      `checkh(v, 8'h5a);
      `checkh(v[s], 1'b0);
      // A size cast keeps the signedness of its operand (IEEE 1800-2023 6.24.1)
      v[3'(pos[0] - 4)] = 1'b1;
      `checkh(v, 8'h5a);
      `checkh(v[3'(pos[0] - 4)], 1'b0);
    end

    begin
      // Test: a part-select partly out of range reads its bits in range
      bit [7:0] v;
      logic [7:0] lv;
      bit [94:0] w;
      int k;
      bit signed [2:0] s;
      v = 8'ha5;
      lv = 8'ha5;
      w = {95{1'b1}} >> 1;
      k = pos[0] - 9;
      `checkh(v[k-:2], 2'b10);
      k = pos[5];
      `checkh(v[k+:3], 3'b010);
      k = pos[0] - 2;
      `checkh(v[k+:2], 2'b01);
`ifdef X_ONE
      `checkh(lv[k+:2], 2'b11);
`else
      `checkh(lv[k+:2] & 2'b01, 2'b01);
`endif
      k = pos[0] + 85;
      `checkh(w[k+:2], 2'b00);
      k = pos[0] + 84;
      `checkh(w[k+:3], 3'b001);
      k = 32'h8000_0000 + pos[0] - 9;
      `checkh(v[k+:2], 2'b00);
      s = 3'(pos[5] - 1);
      `checkh(v[s+:4], 4'b0100);
    end

    begin
      // Test: a position far above a range near the most negative integer reads no bit, while
      // one just below it reads its bits in range
      bit [32'sh8000_0009:32'sh8000_0002] v;
      int k;
      v = 8'(pos[0] - 8);
      k = 32'sh7fff_fff6 + pos[0];
      `checkh(v[k+:4], 4'b0000);
      k = 32'sh8000_0000 + pos[0] - 9;
      `checkh(v[k+:4], 4'b0100);
    end

    begin
      // Test: an index whose wrapped arithmetic is not aligned reads only its bits in range
      bit [95:0] v;
      int unsigned k;
      v = 96'(pos[0] - 8) << 95;
      k = 32'h5555_5575 + pos[0] - 9;
      `checkh(v[(k * 32'd3)+:3], 3'b001);
    end

    begin
      // Test: the same from an unsigned index, also into an ascending range
      bit [7:0] v;
      logic [7:0] lv;
      // verilator lint_off ASCRANGE
      bit [0:7] asc;
      // verilator lint_on ASCRANGE
      int unsigned u;
      v = 8'ha5;
      lv = 8'ha5;
      asc = 8'h5b;
      u = 32'(pos[0] - 9);
      `checkh(v[u-:2], 2'b10);
`ifdef X_ONE
      `checkh(lv[u-:2], 2'b11);
`else
      `checkh(lv[u-:2] & 2'b10, 2'b10);
`endif
      u = 32'(pos[0] - 2);
      `checkh(asc[u+:2], 2'b10);
      u = 32'hffff_fff6 + pos[0];
      `checkh(v[u-:2], 2'b00);
      `checkh(asc[u+:2], 2'b00);
    end

    begin
      // Test: 4-state vector writes out of range are ignored
      logic [7:0] v;
      foreach (pos[n]) begin
        v = 8'h5a;
        v[pos[n]] = 1'b1;
        `checkh(v, 8'h5a);
      end
    end

    begin
      // Test: a part-select partly above the vector writes and reads its bits in range
      bit [7:0] v;
      int k;
      k = pos[0] - 2;
      v = 8'h00;
      v[k+:2] = 2'b11;
      `checkh(v, 8'h80);
      `checkh(v[k+:2], 2'b01);
    end

    // Test: constant functions write only bits in range
    `checkh(SET_BELOW, 8'h00);
    `checkh(SET_LOW, 8'h01);
    `checkh(SET_TOP, 8'h80);
    `checkh(SET_NEGATIVE, 8'h00);
    `checkh(SET_HUGE, 8'h00);
    `checkh(GET_NEGATIVE, 1'b0);
    `checkh(GET_FAR, 1'b0);

    // Test: forcing and releasing a bit out of range do nothing
    forced = 8'h5a;
    // verilator lint_off SELRANGE
    force forced[32'shffff_ffff] = 1'b1;
    `checkh(forced, 8'h5a);
    release forced[32'shffff_ffff];
    // verilator lint_on SELRANGE
    `checkh(forced, 8'h5a);

    begin
      // Test: a blocking assignment with an intra-assignment timing control selects its bit
      // when the wait ends, and a nonblocking one when it is scheduled
      bit [7:0] v;
      int k;
      event go;
      v = '0;
      k = pos[0] - 1;
      fork
        v[k] = #2 1'b1;
        #1 k = 1;
      join
      `checkh(v, 8'h02);
      k = 2;
      fork
        v[k] = #2 1'b1;
        #1 k = pos[0];
      join
      `checkh(v, 8'h02);
      k = pos[0];
      fork
        v[k] = @(go) 1'b1;
        begin
          #1 k = 3;
          ->go;
        end
      join
      `checkh(v, 8'h0a);
      k = 4;
      fork
        v[k] <= #2 1'b1;
        #1 k = pos[0];
      join
      #2;
      `checkh(v, 8'h1a);
      k = pos[0];
      fork
        v[k] <= #2 1'b1;
        #1 k = 5;
      join
      #2;
      `checkh(v, 8'h1a);
    end

    begin
      // Test: a position shifted by a 64-bit count is written after the wait
      bit [7:0] v;
      int seed;
      seed = pos[0];
      v = '0;
      v[($random(seed) << 64'h1_0000_0000)+:2] = #2 2'b01;
      `checkh(v, 8'h01);
    end

    begin
      // Test: a select written by the value of such an assignment is selected before the wait,
      // and the target is still written after it
      bit [7:0] v;
      int k;
      int x;
      v = '0;
      k = pos[0];
      x = 0;
      x = #2 set_one(v[k]);
      `checkh(x, 7);
      `checkh(v, 8'h00);
      fork
        x = #2 set_one(v[k]);
        #1 k = 1;
      join
      `checkh(v, 8'h00);
    end

    begin
      // Test: the same for an unpacked array element
      int arr[4];
      int k;
      arr = '{0, 0, 0, 0};
      k = pos[0];
      fork
        arr[k] = #2 7;
        #1 k = 1;
      join
      `checkh(arr[1], 7);
    end

    // Test: releasing a part-select partly above the vector releases its bit in range
    force driven[7] = 1'b1;
    #1;
    `checkh(driven, 8'h80);
    // verilator lint_off SELRANGE
    release driven[7+:2];
    // verilator lint_on SELRANGE
    #1;
    `checkh(driven, 8'h00);

    begin
      // Test: a part-select wider than 64 bits partly below or above the vector reads its bits
      // in range
      longint i;
      wide_asc = 128'h83aa_ad63_1097_8b7d_b29b_8ac4_31a3_4214;
      wide_desc = 128'h83aa_ad63_1097_8b7d_b29b_8ac4_31a3_4214;
      wide_asc_ones = '1;
      wide_desc_ones = '1;
      i = longint'(pos[0] + 6);
      // verilator lint_off SELRANGE
      `checkh(wide_asc[(i-16)+:65], 65'h0_83aa_ad63_1097_8b7d);
      `checkh(wide_asc[(i+50)+:65], 65'h0_ca6e_2b10_c68d_0850);
      `checkh(wide_desc[(i-16)+:65], 65'h1_6537_1588_6346_8428);
      `checkh(wide_desc[(i+50)+:65], 65'h0_41d5_56b1_884b_c5be);
      `checkh(wide_desc[(i+120)-:65], 65'h0_0107_555a_c621_2f16);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: so does one of the element a queue method returns, which is popped once
      bit [127:0] pending[$];
      bit [64:0] got;
      int at;
      at = pos[0] + 55;
      pending.push_back(128'h0123_4567_89ab_cdef_fedc_ba98_7654_3210);
      pending.push_back(128'h0123_4567_89ab_cdef_fedc_ba98_7654_3210);
      // verilator lint_off SELRANGE
      got = pending[$][at+:65];
      `checkh(got, 65'h0_0123_4567_89ab_cdef);
      got = pending.pop_front()[at+:65];
      `checkh(got, 65'h0_0123_4567_89ab_cdef);
      got = pending.pop_front()[at*3+:65];
      `checkh(got, 65'h0);
      // verilator lint_on SELRANGE
      `checkh(pending.size(), 0);
    end

    begin
      // Test: a bit past a lane of a popped element reads zero
      bit [1:0][3:0] lanes_q[$];
      int j;
      bit got;
      lanes_q.push_back(8'h10);
      j = pos[0] - 5;
      got = lanes_q.pop_back()[0][j];
      `checkh(got, 1'b0);
      `checkh(lanes_q.size(), 0);
    end

    begin
      // Test: a selection of a part-select partly below the vector reads its bits in range
      bit [7:0] v;
      v = 8'hb6 ^ 8'(pos[0] - 9);
      // verilator lint_off SELRANGE
      `checkh(low_nibble(v[-2+:8]), 4'b1000);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: a part-select written partly out of range writes only its bits in range, with
      // the matching bits of the value (IEEE 1800-2023 11.5.1)
      int k1;
      int k6;
      int k60;
      int kneg;
      bit [5:0] k2;
      longint kl;
      bit [7:0] v;
      // verilator lint_off ASCRANGE
      bit [0:7] u;
      // verilator lint_on ASCRANGE
      logic [7:0] l;
      bit [1:0] n;
      bit [99:0] w;
      bit [3:0][7:0] pa;
      bit [7:0] mem[4];
      part_s s;
      k1 = pos[0] - 8;
      k6 = pos[0] - 3;
      k60 = pos[0] + 51;
      kneg = pos[0] - 10;
      k2 = 6'(pos[0] - 7);
      kl = longint'(pos[0]) - 8;
      v = 8'h00;
      v[k1-:3] = 3'b100;
      `checkh(v, 8'h02);
      v = 8'h00;
      v[kl-:3] = 3'b100;
      `checkh(v, 8'h02);
      v = 8'hff;
      v[k1-:3] = 3'b000;
      `checkh(v, 8'hfc);
      v = 8'h00;
      v[kneg+:3] = 3'b110;
      `checkh(v, 8'h03);
      v = 8'h00;
      v[k6+:3] = 3'b011;
      `checkh(v, 8'hc0);
      // verilator lint_off SELRANGE
      v = 8'h00;
      v[1-:3] = 3'b100;
      `checkh(v, 8'h02);
      v = 8'h00;
      v[-1+:3] = 3'b110;
      `checkh(v, 8'h03);
      // verilator lint_on SELRANGE
      u = 8'h00;
      u[kneg+:3] = 3'b011;
      `checkh(u, 8'hc0);
      l = 8'h00;
      l[k1-:3] = 3'b111;
      `checkh(l, 8'h03);
      n = 2'b00;
      // verilator lint_off SELRANGE
      n[k2-:5] = 5'b01000;
      // verilator lint_on SELRANGE
      `checkh(n, 2'b10);
      w = '0;
      w[k60-:70] = '1;
      `checkh(w, {39'b0, {61{1'b1}}});
      v = 8'h80;
      v[0] <= 1'b1;
      v[k1-:3] <= 3'b010;
      #1;
      `checkh(v, 8'h81);
      v = 8'h00;
      v[k1-:3] = #1 3'b111;
      `checkh(v, 8'h03);
      mem = '{default: '0};
      mem[2][7] <= 1'b1;
      mem[2][k1-:3] <= 3'b011;
      #1;
      `checkh(mem[2], 8'h81);
      // Of a packed array element and of a packed struct member, not reaching the others
      pa = '0;
      pa[2][k1-:3] = 3'b111;
      `checkh(pa, 32'h0003_0000);
      pa = '0;
      pa[2][k6+:3] = 3'b111;
      `checkh(pa, 32'h00c0_0000);
      s = '0;
      s.f[k1-:3] = 3'b111;
      `checkh(s, 16'h0030);
      s = '0;
      s.f[k6+:3] = 3'b111;
      `checkh(s, 16'h0c00);
      // verilator lint_off SELRANGE
      pa = '0;
      pa[2][1-:3] = 3'b111;
      `checkh(pa, 32'h0003_0000);
      s = '0;
      s.f[6+:3] = 3'b111;
      `checkh(s, 16'h0c00);
      // verilator lint_on SELRANGE
      `checkh(part_cont, 8'h02);
    end

    begin
      // Test: a part-select written partly out of range by nonblocking assignments writes only
      // its bits in range, after earlier ones to the same vector
      part_c c;
      c = new;
      part_k = pos[0] - 8;
      part_n = pos[0] - 6;
      part_mixed[5] = 1'b1;
      #1 part_clk = 1;
      #1;
      `checkh(part_nba, 8'h85);
      `checkh(part_mixed, 8'h61);
      `checkh(part_big[3], 8'ha1);
      `checkh(part_loop[0], 8'h01);
      `checkh(part_loop[1], 8'h81);
      `checkh(part_loop[2], 8'h01);
      `checkh(part_loop[3], 8'h00);
      c.set(part_k);
      #1;
      `checkh(c.m, 8'h81);
      part_sel = 2'd0;
      #1;
      `checkh(part_comb, 8'h00);
      part_sel = 2'd1;
      #1;
      `checkh(part_comb, 8'h10);
      `checkh(part_comb_loop, 8'h07);
      part_sel = 2'd2;
      #1;
      `checkh(part_comb, 8'h30);
      `checkh(part_comb_loop, 8'h03);
    end

    begin
      // Test: part-selects at signed positions known to be within the vector, written and read
      bit [1:0] i;
      bit [31:0] w;
      i = 2'(pos[0]);
      w = '0;
      w[i*8+7-:8] = 8'ha5;
      `checkh(w, 32'h0000_a500);
      `checkh(w[i*8+7-:8], 8'ha5);
      `checkh(w[(int'(i)*8+2)-:3], 3'h5);
      w[(int'(i)*8+2)-:3] = 3'h2;
      `checkh(w, 32'h0000_a200);
    end

    begin
      // Test: a position is evaluated once though a select within its element is out of range,
      // also after an intra-assignment delay
      bit [3:0] arr[4];
      bit [3:0][3:0] pk;
      bit [3:0][2:0] p3;
      int kneg;
      kneg = pos[0] - 10;
      arr = '{default: '0};
      pk = '0;
      calls = 0;
      arr[pick()][kneg] = #1 1'b1;
      `checkh(calls, 1);
      calls = 0;
      pk[pick()][kneg] = #1 1'b1;
      `checkh(calls, 1);
      p3 = '0;
      calls = 0;
      // verilator lint_off SELRANGE
      p3[pick_int()][-1] = #1 1'b1;
      // verilator lint_on SELRANGE
      `checkh(calls, 1);
      `checkh(p3, 12'h0);
      `checkh(pk, 16'h0);
      `checkh(arr[2], 4'h0);
    end

    begin
      // Test: bits above a signed 2-state value read as zeros, not as copies of its sign bit
      bit signed [15:0] sv;
      bit signed [14:1] so;
      int k;
      sv = 16'shf2b7 ^ 16'(pos[0] - 9);
      so = 14'sh32b7 ^ 14'(pos[0] - 9);
      k = pos[0] - 1;
      // verilator lint_off SELRANGE
      `checkh(sv[8+:16], 16'h00f2);
      `checkh(sv[23:8], 16'h00f2);
      `checkh(sv[k+:16], 16'h00f2);
      `checkh(so[8+:15], 15'h0065);
      `checkh(so[22:8], 15'h0065);
      // verilator lint_on SELRANGE
    end
    begin
      // Test: an output argument writes only the bits of its part-select in range
      bit [6:0] s7;
      logic [6:0] l7;
      bit [39:0] q40;
      bit [99:0] s100;
      bit signed [64:0] k65;
      longint lut[4];
      int ki;
      int r;
      // verilator lint_off SELRANGE
      s7 = '0;
      set_wide(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h5e);
      s7 = '0;
      set_wide(s7[1+:70]);
      `checkh(s7, 7'h5e);
      s7 = '0;
      set_wide(s7[next_pos(69)-:70]);
      `checkh(s7, 7'h6f);
      s7 = '0;
      set_wide(s7[next_pos(-3)+:70]);
      `checkh(s7, 7'h3d);
      s7 = 7'h1f;
      set_wide(s7[next_pos(5)+:70]);
      `checkh(s7, 7'h7f);
      s7 = 7'h11;
      set_wide(s7[next_pos(7)+:70]);
      `checkh(s7, 7'h11);
      set_wide(s7[next_pos(-100)+:70]);
      `checkh(s7, 7'h11);
      l7 = '0;
      set_wide(l7[next_pos(-3)+:70]);
      `checkh(l7, 7'h3d);
      q40 = '0;
      set_wide(q40[next_pos(1)+:70]);
      `checkh(q40, 40'hcf13579bde);
      s100 = '0;
      set_wide(s100[next_pos(40)+:70]);
      `checkh(s100, 100'h123456789abcdef0000000000);
      s7 = '0;
      r = set_wide_ret(s7[next_pos(-3)+:70]);
      `checkh(s7, 7'h3d);
      `checkh(r, 3);
      // An inout argument keeps its position check
      s7 = 7'h05;
      add_one(s7[next_pos(1)+:3]);
      `checkh(s7, 7'h07);
      // A wide position of many terms
      k65 = 65'(next_pos(-3));
      ki = next_pos(1);
      lut = '{default: 0};
      s7 = '0;
      set_wide(s7[k65+lut[ki-1]+lut[ki]+lut[ki+1]+lut[ki+2]+lut[ki-1]+lut[ki]+lut[ki+1]+:70]);
      `checkh(s7, 7'h3d);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: an inout argument reads and writes only the bits of its part-select in range,
      // copied out when the call returns, before its result is assigned
      bit [6:0] s7;
      logic [6:0] l7;
      bit [99:0] s100;
      bit [6:0] x;
      bit [6:0] t7;
      bit [7:0] v8;
      int r;
      bit signed [64:0] k65;
      longint lut[4];
      int ki;
      // verilator lint_off SELRANGE
      s7 = 7'h05;
      inc_wide(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h07);
      s7 = 7'h05;
      inc_wide(s7[next_pos(-3)+:70]);
      `checkh(s7, 7'h05);
      s7 = 7'h05;
      inc_wide(s7[next_pos(69)-:70]);
      `checkh(s7, 7'h06);
      s7 = 7'h05;
      inc_wide(s7[next_pos(7)+:70]);
      `checkh(s7, 7'h05);
      l7 = 7'h04;
      set_bit3(l7[next_pos(-3)+:70]);
      `checkh(l7, 7'h05);
      s100 = '0;
      inc_wide(s100[next_pos(40)+:70]);
      `checkh(s100, 100'h100_0000_0000);
      s7 = 7'h05;
      calls = 0;
      inc_wide(s7[pick_int()-1+:70]);
      `checkh(s7, 7'h07);
      `checkh(calls, 1);
      s7 = 7'h05;
      s7 = inc_wide_ret(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h40);
      s7 = 7'h05;
      x = inc_wide_ret(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h07);
      `checkh(x, 7'h40);
      s7 = 7'h05;
      x = '0;
      x <= inc_wide_ret(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h07);
      #1;
      `checkh(x, 7'h40);
      s7 = 7'h05;
      inc_wide_late(s7[next_pos(1)+:70]);
      `checkh(s7, 7'h07);
      s7 = 7'h05;
      add_one(s7[next_pos(5)+:3]);
      `checkh(s7, 7'h25);
      s7 = 7'h05;
      add_one(s7[2+:3]);
      `checkh(s7, 7'h09);
      s7 = 7'h05;
      add_one(s7[3'd2+:3]);
      `checkh(s7, 7'h09);
      v8 = 8'h96;
      change5(v8[-1+:5]);
      `checkh(got5, 5'h0c);
      `checkh(v8, 8'h97);
      v8 = 8'h96;
      change5(v8[3-:5]);
      `checkh(got5, 5'h0c);
      `checkh(v8, 8'h97);
      v8 = 8'h96;
      wait (set5(v8[next_pos(-1)+:5]));
      `checkh(got5, 5'h0c);
      `checkh(v8, 8'h9f);
      // An omitted inout argument is copied out to its default
      dflt_v = 8'h96;
      dflt_k = next_pos(-1);
      change5_dflt();
      `checkh(got5, 5'h0c);
      `checkh(dflt_v, 8'h97);
      dflt_v = 8'h96;
      dflt_k = next_pos(7);
      change5_dflt();
      `checkh(got5, 5'h01);
      `checkh(dflt_v, 8'h16);
      dflt_v = 8'h96;
      dflt_k = next_pos(1);
      change5_dflt();
      `checkh(dflt_v, 8'h9c);
      dflt_v = 8'h96;
      dflt_k = next_pos(-1);
      r = set5_dflt();
      `checkh(dflt_v, 8'h9f);
      `checkh(r, 3);
      // A default of another width than its formal is converted as by an assignment
      // verilator lint_off WIDTH
      dflt_v7 = '0;
      dflt_k = next_pos(-2);
      fill8_dflt();
      `checkh(dflt_v7, 7'h3f);
      dflt_v7 = '0;
      dflt_k = next_pos(6);
      fill8_dflt();
      `checkh(dflt_v7, 7'h40);
      dflt_v = '0;
      dflt_k = next_pos(-2);
      fill6_dflt();
      `checkh(dflt_v, 8'h03);
      dflt_v = '0;
      dflt_k = next_pos(6);
      fill6_dflt();
      `checkh(dflt_v, 8'hc0);
      dflt_v7 = '0;
      dflt_q3 = '0;
      dflt_k = next_pos(-2);
      fill_cat_dflt();
      `checkh(dflt_v7, 7'h3f);
      `checkh(dflt_q3, 3'h7);
      dflt_l7 = '0;
      dflt_k = next_pos(6);
      fill8l_dflt();
      `checkh(dflt_l7, 7'h40);
      // A default wider than its formal is read, not copied out
      dflt_v = 8'hf8;
      set4_dflt();
      `checkh(got4, 4'h8);
      dflt_v = 8'hf8;
      set4_dflt_sel();
      `checkh(dflt_v, 8'hf9);
      // A default converted between real and integral is read, not copied out
      dflt_i = 3;
      inc_real_dflt();
      `checkh(int'(got_r), 3);
      dflt_r = 2.0;
      inc_int_dflt();
      `checkh(got_i, 2);
      dflt_s4 = '0;
      set8_dflt();
      `checkh(dflt_s4, 4'sh5);
      // verilator lint_on WIDTH
      // A default with side effects is evaluated once, and not copied out
      dflt_v = 8'h96;
      draws = 0;
      change5_dflt_impure();
      `checkh(got5, 5'h0b);
      `checkh(draws, 1);
      `checkh(dflt_v, 8'h96);
      s7 = 7'h05;
      t7 = 7'h05;
      x = inc_wide_two(s7[next_pos(1)+:70], t7[next_pos(-3)+:70]);
      `checkh(s7, 7'h07);
      `checkh(t7, 7'h05);
      `checkh(x, 7'h40);
      s7 = 7'h05;
      inc_wide_twice(s7, next_pos(1));
      `checkh(s7, 7'h09);
      s7 = 7'h05;
      flip_bit(s7[next_pos(1)]);
      `checkh(s7, 7'h07);
      flip_bit(s7[next_pos(7)]);
      `checkh(s7, 7'h07);
      s7 = 7'h05;
      inc_wide(s7[1+:70]);
      `checkh(s7, 7'h07);
      // A wide position of many terms
      k65 = 65'(next_pos(1));
      ki = next_pos(1);
      lut = '{default: 0};
      s7 = 7'h05;
      inc_wide(s7[k65+lut[ki-1]+lut[ki]+lut[ki+1]+lut[ki+2]+lut[ki-1]+lut[ki]+lut[ki+1]+:70]);
      `checkh(s7, 7'h07);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: an output or inout argument of a concatenation writes only the bits in range of
      // its part-selects, and reads them as the default outside
      bit [7:0] a;
      logic [7:0] l;
      bit [3:0] b;
      bit [1:0] c;
      int r;
      // verilator lint_off SELRANGE
      a = '0;
      b = '0;
      set8({a[next_pos(-2)+:4], b});
      `checkh(a, 8'h03);
      `checkh(b, 4'hf);
      a = '0;
      b = '0;
      set8({a[next_pos(6)+:4], b});
      `checkh(a, 8'hc0);
      `checkh(b, 4'hf);
      a = 8'h01;
      set8({a[next_pos(7)+:4], b});
      `checkh(a, 8'h81);
      a = '0;
      set8({a[5:2], b});
      `checkh(a, 8'h3c);
      l = '0;
      set8({l[next_pos(-2)+:4], b});
      `checkh(l, 8'h03);
      a = '0;
      b = '0;
      c = '0;
      set8({c, {a[next_pos(-2)+:2], b}});
      `checkh(a, 8'h00);
      `checkh(b, 4'hf);
      `checkh(c, 2'h3);
      a = '0;
      b = '0;
      r = set8_ret({a[next_pos(-1)+:4], b});
      `checkh(a, 8'h07);
      `checkh(r, 7);
      a = 8'h05;
      b = 4'h1;
      inc8({a[next_pos(-2)+:4], b});
      `checkh(a, 8'h05);
      `checkh(b, 4'h2);
      a = 8'h50;
      b = 4'h1;
      inc8({a[next_pos(6)+:4], b});
      `checkh(a, 8'h90);
      `checkh(b, 4'h2);
      a = 8'h20;
      b = 4'hf;
      inc8({a[next_pos(5)+:4], b});
      `checkh(a, 8'h60);
      `checkh(b, 4'h0);
      // verilator lint_on SELRANGE
    end

    begin
      // Test: an argument of another width than its formal is converted as by an assignment,
      // its part-selects written only in range
      bit [7:0] a;
      bit [6:0] s7;
      bit [3:0] b4;
      bit [2:0] q;
      bit signed [7:0] sv8;
      // verilator lint_off WIDTH
      // verilator lint_off SELRANGE
      a = 8'h96;
      q = 3'h3;
      set12({a[next_pos(-2)+:4], q});
      `checkh(a, 8'h95);
      `checkh(q, 3'h5);
      a = 8'h96;
      q = 3'h3;
      set12({a[next_pos(6)+:4], q});
      `checkh(a, 8'h56);
      `checkh(q, 3'h5);
      a = 8'h96;
      q = 3'h3;
      inc6({a[next_pos(-2)+:4], q});
      `checkh(a, 8'h94);
      `checkh(q, 3'h4);
      a = 8'h96;
      q = 3'h3;
      inc10({a[next_pos(-2)+:4], q});
      `checkh(a, 8'h96);
      `checkh(q, 3'h4);
      s7 = '0;
      set3(s7[next_pos(-2)+:4]);
      `checkh(s7, 7'h01);
      s7 = '0;
      set12(s7[next_pos(-1)+:4]);
      `checkh(s7, 7'h06);
      s7 = 7'h7f;
      set3(s7[2+:4]);
      `checkh(s7, 7'h57);
      b4 = 4'hf;
      q = '0;
      set3({b4, q});
      `checkh(b4, 4'h0);
      `checkh(q, 3'h5);
      b4 = '0;
      q = '0;
      set12({b4, q});
      `checkh(b4, 4'h5);
      `checkh(q, 3'h5);
      sv8 = -8'sd2;
      inc10(sv8);
      `checkh(sv8, -8'sd1);
      a = 8'h96;
      q = '0;
      set4s({a[next_pos(-1)+:4], q});
      `checkh(a, 8'h97);
      `checkh(q, 3'h3);
      a = 8'h96;
      q = '0;
      set4s({a[next_pos(6)+:4], q});
      `checkh(a, 8'hd6);
      `checkh(q, 3'h3);
      // Arguments are copied out in order
      a = '0;
      set4_twice({a[next_pos(2)+:2], a[1:0]}, a[3:0]);
      `checkh(a, 8'h0a);
      a = '0;
      sv8 = -8'sd2;
      inc10_set4(sv8, a[next_pos(-2)+:4]);
      `checkh(sv8, -8'sd1);
      `checkh(a, 8'h02);
      begin
        real rv;
        int iv;
        int jv;
        rv = 0.0;
        iv = 0;
        jv = 4;
        a = '0;
        // verilator lint_off REALCVT
        set_reals(rv, iv, jv, a[next_pos(-2)+:4]);
        // verilator lint_on REALCVT
        `checkh(int'(rv), 7);
        `checkh(iv, 2);
        `checkh(jv, 5);
        `checkh(a, 8'h02);
      end
      a = '0;
      set4s(a[1+:6]);
      `checkh(a, 8'h76);
      // verilator lint_on SELRANGE
      // verilator lint_on WIDTH
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

  // A wide part-select written partly out of range from its own vector reads the vector before
  // the write
  bit self_clk = 0;
  int self_p;
  bit [129:0] self_v;
  always @(posedge self_clk) self_v[self_p+:130] = self_v;
  initial begin
    bit [129:0] init;
    init = 130'h3_123abc67_8ff56122_fa637873_11223344;
    self_v = init;
    self_p = pos[0] - 8;
    #1 self_clk = 1;
    #1;
    `checkh(self_v, {init[128:0], init[0]});
  end

  // A bit or part of a vector at a position with a side effect, as an inout or output argument,
  // takes the position once, at the call (IEEE 1800-2023 13.5)
  bit pop_seen;
  bit [1:0] pop_seen2;
  function automatic bit pop_flip(inout bit b);
    pop_seen = b;
    b = !b;
    return 1;
  endfunction
  function automatic bit pop_set(output bit b);
    b = 1;
    return 1;
  endfunction
  function automatic bit pop_inv2(inout bit [1:0] b);
    pop_seen2 = b;
    b = ~b;
    return 1;
  endfunction
  task automatic pop_flip_task(inout bit b);
    pop_seen = b;
    b = !b;
  endtask
  initial begin
    bit [7:0] v;
    bit [7:0] w[3];
    int q[$];
    bit r;
    v = 8'h04;
    q = '{2, 1};
    r = pop_flip(v[q.pop_front()]);
    `checkh(pop_seen, 1'b1);
    `checkh(v, 8'h00);
    `checkh(q.size(), 1);
    v = 8'h00;
    q = '{2, 1};
    r = pop_set(v[q.pop_front()]);
    `checkh(v, 8'h04);
    `checkh(q.size(), 1);
    v = 8'h0c;
    q = '{2, 1};
    r = pop_inv2(v[q.pop_front()+:2]);
    `checkh(pop_seen2, 2'b11);
    `checkh(v, 8'h00);
    `checkh(q.size(), 1);
    v = 8'h04;
    q = '{2, 1};
    pop_flip_task(v[q.pop_front()]);
    `checkh(v, 8'h00);
    `checkh(q.size(), 1);
    // The element's position first, then the bit's
    w[1] = 8'h04;
    q = '{1, 2, 0};
    r = pop_flip(w[q.pop_front()][q.pop_front()]);
    `checkh(pop_seen, 1'b1);
    `checkh(w[1], 8'h00);
    `checkh(q.size(), 1);
    // Out of range: the default is read, and nothing is written
    v = 8'h04;
    q = '{9, 1};
    r = pop_flip(v[q.pop_front()]);
    `checkh(pop_seen, 1'b0);
    `checkh(v, 8'h04);
    `checkh(q.size(), 1);
  end
endmodule
