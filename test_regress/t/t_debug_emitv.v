// DESCRIPTION: Verilator: Dotted reference that uses another dotted reference
// as the select expression
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); $stop; end while(0);

package Pkg;
  localparam PKG_PARAM = 1;

  typedef enum int {
    FOO = 0,
    BAR,
    BAZ
  } enum_t;

  task automatic disable_named;
    begin : named
      #1;
    end
    disable named;
  endtask
endpackage
package PkgImp;
  import Pkg::*;
  export Pkg::*;
endpackage

class Cls;
  bit cg_clk;
  int member = 1;
  local int lmember;
  protected int pmember;
  rand int rmember1;
  rand int rmember2;
  randc bit [1:0] rcmember;
  rand int rarray[3];
  constraint array_values {
    solve rarray[0] before rmember1;
    foreach (rarray[i]) rarray[i] == rmember1 + i;
  }
  static constraint static_c {rmember2 > 0;}
  constraint :initial init_c {rmember1 > 0;}
  constraint :final final_c {rmember2 != 7;}
  covergroup cg_in_class @(posedge cg_clk);
    cp_m: coverpoint member {
      bins one = {1};
      bins two = {2};
    }
  endgroup
  covergroup cg_ref(ref int value);
    cp_ref: coverpoint value;
  endgroup
  function new;
    cg_in_class = new;
  endfunction
  function void method;
    if (this != this) $stop;
  endfunction
  extern function int extf();
  task delay_method;
    #1;
  endtask
  task delay_caller;
    delay_method();
  endtask
endclass

function int Cls::extf();
  return 7;
endfunction

class ClsParam #(type T = int, int P = 1);
  T pval;
  T tq[$];  // Queue post pass descends into the element, so T is reached with m_arrayPost
  localparam int PP = P;
endclass

class ClsParam2 #(
    type T1,
    type T2 = bit,
    parameter P3 = 3,
    parameter int P4 = 4
);
  localparam type LT = int;
  T1 a;
  T2 b;
  LT c;
  localparam int SUM = P3 + P4;
endclass

virtual class VBase;
  rand int pv;
  pure virtual function int vfunc();
  pure constraint pure_c;
endclass

class VDer extends VBase;
  function int vfunc();
    return 1;
  endfunction
  constraint pure_c {pv > 0;}
endclass

interface class IfcRng;
  pure virtual function int ifunc();
endclass

class ImplRng implements IfcRng;
  rand int iv;
  function int ifunc();
    return iv;
  endfunction
endclass

class ClsExt extends Cls;
  constraint :extends init_c {rmember1 < 100;}
  function int inherited();
    return rmember1 + member;
  endfunction
endclass

function int rand_restricted(Cls obj, int member);
  return obj.randomize() with (rmember1, rmember2) { rmember1 < member; rmember2 < member; };
endfunction

interface Iface (
   input clk
);
  logic ifsig;
  modport mp(input ifsig);
endinterface

module t (/*AUTOARG*/
  // Inputs
  clk, in
  );
  input clk;
  input in;

  // verilator lint_off UNPACKED

  typedef enum [2:0] {
            ZERO,
            ONE = 1
  } e_t;

  typedef struct packed {
    e_t a;
  } ps_t;
  typedef struct {
    logic signed [2:0] a;
    rand logic [1:0] b;
  } us_t;
  typedef union {
    logic a;
  } union_t;

  const ps_t ps[3];
  const int c_scalar = 5;
  us_t us;
  union_t unu;

  // Signedness differing from the keyword's default
  int unsigned uns_int;

  // Ascending packed range: the declared direction must survive
  /* verilator lint_off ASCRANGE */
  logic [2:3] ascending_packed;
  /* verilator lint_on ASCRANGE */

  // Unnamed enum in an array, sized for a parameter
  typedef enum bit {
    BIT_LOW,
    BIT_HIGH
  } [1:0] enum_pair_t;
  localparam int LP_ENUM_PAIR_BITS = $bits(enum_pair_t);

  // Typedef of a queue: the dimension belongs after the typedef's name
  typedef int queue_t[$];
  queue_t queue_of_t;

  // Unpacked struct with an unpacked array member
  typedef struct {
    logic [3:0] marr[2];
  } usarr_t;
  usarr_t usarr;

  // Reference to a named enum, so the dtype is emitted by name rather than re-expanded
  e_t plain_enum;

  /* verilator lint_off ENUMVALUE */
  // No item has this value, so the lookup runs off the end and prints the number
  localparam e_t LP_ENUM_ODD = e_t'(7);
  // Pre-width this is a bare Const while ONE has no value yet, so the item's
  // value can be missing during the lookup
  localparam e_t LP_ENUM_ONE = 1;
  /* verilator lint_on ENUMVALUE */

  // Real to integral; its own variable, as 'i1' is written elsewhere
  int r2i;

  // Implicit type with explicit signedness
  wire signed [3:0] implicit_signed = 4'sb1;

  // Class references: a handle array, a specialization
  Cls cls_arr[3];
  ClsExt cls_ext;
  ClsParam #(bit, 2) cls_param;
  ClsParam2 #(byte, bit, 1, 2) cls_param2;
  VDer vder;

  integer i1;
  int array[3];
  initial array = '{1,2,3};
  logic [63:32] downto_32 = '0;

  function automatic int ident(int value);
     return value;
  endfunction

  // An automatic event, of a design assigning events
  class EventPair;
    event a, b;
    function void merge();
      a = b;
    endfunction
  endclass
  task automatic local_event();
    event e;
    if (e.triggered) $write("");
  endtask
  initial local_event();

  function automatic e_t capture_enum(input bit value);
    return value ? ONE : ZERO;
  endfunction
  string capture_enum_text;
  initial capture_enum_text = $sformatf("%p", capture_enum(in));

  Iface the_ifaces [3:0] (.*);
  localparam int CP_SCOPE_PARAM = ClsParam#(bit, 2)::PP;

  if (1) begin : iface_scope
    Iface nested_iface (.*);
    initial if (nested_iface.ifsig) $write("");
  end

  initial begin
    if ($test$plusargs("HELLO")) $display("Hello argument found.");
    if (Pkg::FOO == 0) $write("");
    if (ZERO == 0) $write("");
    $display("%p", e_t'(in));
    if ($value$plusargs("TEST=%d", i1))
      $display("value was %d", i1);
    else
      $display("+TEST= not found");
    if (downto_32[33]) $write("");
    if (downto_32[ident(33)]) $write("");
    if (|downto_32[48:40]) $write("");
    if (|downto_32[55+:3]) $write("");
    if (|downto_32[60-:7]) $write("");
    if (array[i1+:2] == array[1:2]) $write("");
    if (the_ifaces[2].ifsig) $write("");
    #1 $write("After #1 delay");
    wait(clk == 1) $write("After wait(clk == 1)");
  end

  bit [6:5][4:3][2:1] arraymanyd[10:11][12:13][14:15];

  reg [15:0] pubflat /*verilator public_flat_rw @(posedge clk) */;

  reg [15:0] pubflat_r;
  wire [15:0] pubflat_w = pubflat;

  // Variable part-select whose base is no longer a VarRef at late stages
  logic [15:0] concat_src;
  assign concat_src = {pubflat_r[7:0], pubflat_w[15:8]};
  logic [3:0] sel_idx;
  wire [1:0] var_part = concat_src[sel_idx +: 2];

  // A tri-type net, for verilogKwd's isTristate() form
  tri [1:0] tri_sig;
  assign tri_sig = in ? 2'b01 : 2'bz;
  int fd;
  int i;

  int q[$];
  typedef bit [23:0] b24_q_t[$];
  b24_q_t q24;
  int qb[$ : 3];
  int stream_cont;
  assign stream_cont = {>>{q}};  // AstStreamCheck of a continuous assignment
  int assoc[string];
  int assocassoc[string][real];
  logic [7:0] assoc4[string];
  logic [7:0] wild4[*];
  int dyn[];
  int qfixed[2];
  initial qfixed = {q};  // AstCvtQueueToUnpack keeping its size check
  int qfixed2[2];
  initial qfixed2 = q;  // AstCvtQueueToUnpack
  int rows[int][0:1];
  int rows_down[int][1:0];
  initial rows_down = rows;  // AstCvtUnpackToUnpack

  typedef struct packed {
    logic nn1;
  } nested_named_t;
  typedef struct packed {
    struct packed {
      logic nn2;
    } nested_anonymous;
    nested_named_t nested_named;
    logic [11:10] nn3;
  } nibble_t;
  nibble_t [5:4] nibblearray[3:2];
  logic after_struct_packed;

  task t;
    $display("stmt");
  endtask
  function int f(input int v);
    $display("stmt");
    return v == 0 ? 99 : ~v + 1;
  endfunction
  function automatic void refports(ref int rq[$], ref int ra[string], ref int rd[],
                                   input int withdef = 5);
    rq.push_back(withdef);
    ra["k"] = 1;
    rd = new[1];
  endfunction
  function automatic void shallow_copy(input Cls src, output Cls copyp);
    copyp = new src;
  endfunction

  // Implicit port type with explicit signedness
  function automatic int implicit_ports(input signed [3:0] sa);
    return int'(sa);
  endfunction
  function automatic logic signed [7:0] signed_val();
    return -1;
  endfunction
  import "DPI-C" pure function int dpi_pure(input int a);
  import "DPI-C" context function int dpi_ctx(input int a);
  import "DPI-C" dpi_c_name = function int dpi_renamed(input int a);
  import "DPI-C" task dpi_task_i(input int a);
  import "DPI-C" function int dpi_two(input int a, input int b);
  import "DPI-C" function int dpi_def(input int a = 7);
  export "DPI-C" function dpi_exported;
  function int dpi_exported(input int a);
    return a + 1;
  endfunction
  export "DPI-C" task dpi_exported_task;
  task dpi_exported_task(input int a);
    $display("exported task %0d", a);
  endtask
  import "DPI-C" function void dpii_open(input bit [] h[]);

  sub sub(.*);
  seq_event seq_event(.*);
  noparens_call noparens_call ();
  defparam_gen dpg();

  logic [2:0] pm_out;
  param_mod #(.PT(byte), .PW(3)) pm (
      .pin(8'sd1),
      .pout(pm_out)
  );

  initial begin
    int other;
    begin //unnamed
      for (int i = 0; i < 3; ++i) begin
        other = f(i);
        $display("stmt %d %d", i, other);
        t();
      end
    end
    begin : named
      $display("stmt");
    end : named
  end
  final begin
    $display("stmt");
  end

  always @ (in) begin
    $display("stmt");
  end
  always @* begin
    $display("star %x", in);
  end
  always @ (posedge clk) begin
    $display("posedge clk");
    pubflat_r <= pubflat_w;
  end
  always @ (negedge clk) begin
    $display("negedge clk, pfr = %x", pubflat_r);
  end

  int cyc;
  int fo;
  int sum /*verilator forceable*/;
  real r;
  real rm;
  string str;
  int mod_val;
  int mod_res;
  always_ff @ (posedge clk) begin
    cyc <= cyc + 1;
    r <= r + 0.01;
    rm <= r * 1.5;
    fo = cyc;
    sub.inc(fo, sum);
    sum = sub.f(sum);
    $display("[%0t] sum = %d", $time, sum);
    $display("a?= %d", $c(1) ? $c32(20) : $c32(30));
    if (sum inside {[20 +/- 2]}) $display("tolerance");

    $c(";");
    $display("%d", $c("0"));
    fd = $fopen("/dev/null");
    $fclose(fd);
    fd = $fopen("/dev/null", "r");
    $fgetc(fd);  //  stmt
    $fflush(fd);
    $fscanf(fd, "%d", sum);
    $fscanf(fd, str, sum);
    $fdisplay("i = ", sum);
    $fwrite(fd, "hello");
    $readmemh(fd, array);
    $readmemh(fd, array, 0);
    $readmemh(fd, array, 0, 0);

    sum = 0;
    for (int i = 0; i < cyc; ++i) begin
      sum += i;
      if (sum > 10) break;
      else sum += 1;
    end
    // Loop with many iterations
    for (int i = 0; i < 100; ++i) sum += i;
    if (cyc == 99) $finish;
    if (cyc == 100) $stop;

    case (in)  // synopsys full_case parallel_case
      1: $display("1");
      default: $display("default");
    endcase
    priority case (in)
      1: $display("1");
      default: $display("default");
    endcase
    unique case (in)
      1: $display("1");
      default: $display("default");
    endcase
    unique0 case (in)
      1: $display("1");
      default: $display("default");
    endcase
    if (in) $display("1"); else $display("0");
    priority if (in) $display("1"); else $display("0");
    unique if (in) $display("1"); else $display("0");
    unique0 if (in) $display("1"); else $display("0");

    $display($past(cyc), $past(cyc, 1));

    str = $sformatf("cyc=%d", cyc);
    $display("str = %s", str);
    $display("struct = %p", ps);
    $display("%% [%t] [%t] to=%o td=%d", $time, $realtime, $time, $time);
    $sscanf("foo=5", "foo=%d", i);
    $sscanf("foo=5", str, i);
    $printtimescale;
    if (i != 5) $stop;

    sum = $random;
    sum = $random(10);
    sum = $urandom;
    sum = $urandom(10);

    sum = array.sum with (item * 2);

    if (Pkg::PKG_PARAM != 1) $stop;
    sub.r = 62.0;
    `checkd(sub.sub_gen.SUB_B, 2'd1);

    mod_res = mod_val % 5;

    if (str.len() > 0) $write("");  // AstLenN
    sum = f(.v(1));  // Named argument
    r2i = int'(r);  // Real to integral: rounds
    if (r2i != 0) $write("");
    refports(q, assoc, dyn);
    sum = read_cref_of(assoc);  // Element by const ref, its source line numbered
    sum = dpi_pure(1) + dpi_ctx(2) + dpi_renamed(3);
    sum = dpi_two(1, 2) + dpi_def();
    dpi_task_i(4);
    dpi_exported_task(5);
    if (plain_enum == LP_ENUM_ODD || plain_enum == LP_ENUM_ONE) $write("");
    if (pm_out != 0) $write("");
    // Selects by the kind of their base node, as visit(AstSel*) switches on it:
    //   VarRef    - ascending_packed[2]
    //   VarXRef   - sub.xr_vec[1]              (cross-module)
    //   MemberSel - cls_ext.member[1]          (class member)
    //   StructSel - us.a[1]                    (unpacked struct member)
    //   ArraySel  - arraymanyd[10][12][14][6]  (unpacked element, then packed)
    //   Sel       - arraymanyd[...][6][4][2]   (select of a select)
    if (us.a[1]) $write("");
    if (c_scalar != 5) $stop;
    if (sub.xr_vec[1]) $write("");
    if (cls_ext != null && cls_ext.member[1]) $write("");
    sum = implicit_ports(-4'sd1);
    if (implicit_signed < 0) $write("");
    if (cls_ext != null && cls_ext.inherited() != 0) $write("");
    if (cls_param2 != null && cls_param2.SUM != 0) $write("");
    sum = dpi_exported(3);
    if (cls_arr[0] == null) $write("");
    if (cls_param.PP != 2) $write("");
    if (vder.vfunc() != 1) $write("");
    if (after_struct_packed) $write("");
    if (ps[0].a == ONE) $write("");
    if (ascending_packed[2]) $write("");
    if (uns_int > 0) $write("");
    // verilator lint_off SELRANGE
    if (ascending_packed[uns_int+:4] != 0) $write("");
    // verilator lint_on SELRANGE
    if (usarr.marr[0] != 0) $write("");
    if (arraymanyd[10][12][14][6][4][2]) $write("");
    if (var_part != 0) $write("");
    if (tri_sig[0]) $write("");
    if (cls_param.tq.size() != 0) $write("");
    if (CP_SCOPE_PARAM != 2) $write("");
    sel_idx <= cyc[3:0];
    queue_of_t.push_back(1);
    if (q[$] != q[$ - 1]) $write("");  // AstQueueSel from the back
    i = {>>{q}};  // AstStreamCheck of a queue streamed into a fixed-size target
    {>>{q}} = 40'h0;  // AstStreamCheck of a source that is not a whole number of elements
    q24 = b24_q_t'({>>{q}});  // AstCvtArrayToArray of a checked bit-stream cast
    i = int'({>>{q}});  // AstCvtArrayToArray of a checked bit-stream cast to a fixed size

    $display("%g", $log10(r));
    $display("%g", $ln(r));
    $display("%g", $exp(r));
    $display("%g", $sqrt(r));
    $display("%g", $floor(r));
    $display("%g", $ceil(r));
    $display("%g", $sin(r));
    $display("%g", $cos(r));
    $display("%g", $tan(r));
    $display("%g", $asin(r));
    $display("%g", $acos(r));
    $display("%g", $atan(r));
    $display("%g", $sinh(r));
    $display("%g", $cosh(r));
    $display("%g", $tanh(r));
    $display("%g", $asinh(r));
    $display("%g", $acosh(r));
    $display("%g", $atanh(r));

    if ($sampled(cyc[1])) $write("");
    if ($rose(cyc)) $write("");
    if ($fell(cyc)) $write("");
    if ($stable(cyc)) $write("");
    if ($changed(cyc)) $write("");
    if ($past(cyc[1])) $write("");

    if ($rose(cyc, @clk)) $write("");
    if ($fell(cyc, @clk)) $write("");
    if ($stable(cyc, @clk)) $write("");
    if ($changed(cyc, @clk)) $write("");
    if ($past(cyc[1], 5)) $write("");
    if ($past(cyc[1], 1, , @clk)) $write("");
    if (signed_val()[3:0] != 4'hf) $stop;
    force sum = 10;
    repeat (2) if (sum != 10) $stop;
    release sum;
  end

  // verilog_format: off  // verible does not support clocking events inside sequence declarations
  sequence s_clocked;
    @(posedge clk) in
  endsequence
  // verilog_format: on

  assert_seq_clocked: assert property (s_clocked);

  property p;
    @(posedge clk) ##1 sum[0]
  endproperty
  property p1;
    @(clk) sum[0]
  endproperty
  property p_args(x, y);
    @(posedge clk) x
  endproperty
  property p_chain;
    p_args(in, sum[1])
  endproperty

  assert_chain: assert property (p_chain);

  property p_local;
    int captured;
    @(posedge clk) (in, captured = sum) |-> ##1 (sum != captured);
  endproperty
  assert property (p_local);

  property p_local_random;
    int drawn;
    @(posedge clk) (in, drawn = $urandom) |-> ##1 (sum != drawn);
  endproperty
  assert property (p_local_random);

  property p_local_time;
    time stamp;
    @(posedge clk) (in, stamp = $time) |-> ##1 (stamp != $time);
  endproperty
  assert property (p_local_time);

  assert property (@(clk) not ##1 in);
  cover property (@(posedge clk) not strong (in ##1 sum[0]));

  initial begin
    assert_simple_immediate_else: assert(0) else $display("fail");
    assert_simple_immediate_stmt: assert(0) $display("pass");
    assert_simple_immediate_stmt_else: assert(0) $display("pass"); else $display("fail");

    $assertoff(0, assert_simple_immediate_else);
    $asserton(1, assert_simple_immediate_stmt);
    $assertoff(1);

    assume_simple_immediate: assume(0);
    assume_simple_immediate_else: assume(0) else $display("fail");
    assume_simple_immediate_stmt: assume(0) $display("pass");
    assume_simple_immediate_stmt_else: assume(0) $display("pass"); else $display("fail");
  end

  assert_observed_deferred_immediate: assert #0 (0);
  assert_observed_deferred_immediate_else: assert #0 (0) else $display("fail");
  assert_observed_deferred_immediate_stmt: assert #0 (0) $display("pass");
  assert_observed_deferred_immediate_stmt_else: assert #0 (0) $display("pass"); else $display("fail");

  assume_observed_deferred_immediate: assume #0 (0);
  assume_observed_deferred_immediate_else: assume #0 (0) else $display("fail");
  assume_observed_deferred_immediate_stmt: assume #0 (0) $display("pass");
  assume_observed_deferred_immediate_stmt_else: assume #0 (0) $display("pass"); else $display("fail");

  assert_final_deferred_immediate: assert final (0);
  assert_final_deferred_immediate_else: assert final (0) else $display("fail");
  assert_final_deferred_immediate_stmt: assert final (0) $display("pass");
  assert_final_deferred_immediate_stmt_else: assert final (0) $display("pass"); else $display("fail");

  assume_final_deferred_immediate: assume final (0);
  assume_final_deferred_immediate_else: assume final (0) else $display("fail");
  assume_final_deferred_immediate_stmt: assume final (0) $display("pass");
  assume_final_deferred_immediate_stmt_else: assume final (0) $display("pass"); else $display("fail");

  property prop();
    @(posedge clk) 0
  endproperty

  assert_concurrent: assert property (prop);
  assert_concurrent_else: assert property(prop) else $display("fail");
  assert_concurrent_stmt: assert property(prop) $display("pass");
  assert_concurrent_stmt_else: assert property(prop) $display("pass"); else $display("fail");

  assume_concurrent: assume property(prop);
  assume_concurrent_else: assume property(prop) else $display("fail");
  assume_concurrent_stmt: assume property(prop) $display("pass");
  assume_concurrent_stmt_else: assume property(prop) $display("pass"); else $display("fail");

  cover_concurrent: cover property(prop);
  cover_concurrent_stmt: cover property(prop) $display("pass");

  cover_sequence_concurrent: cover sequence (@(posedge clk) in ##1 in);

  assert_prop_always: assert property (@(posedge clk) always [0:3] in);
  assert_prop_s_always: assert property (@(posedge clk) s_always [1:2] in);
  assert_prop_eventually: assert property (@(posedge clk) eventually [0:3] in);
  assert_prop_s_eventually: assert property (@(posedge clk) s_eventually in);
  assert_prop_overlap_impl: assert property (@(posedge clk) in |-> in);
  assert_prop_nonoverlap_impl: assert property (@(posedge clk) in |=> in);
  assert_prop_match_item: assert property (@(posedge clk) (in, $display("match")) |-> in);
  assert_prop_overlap_fb: assert property (@(posedge clk) in #-# in);
  assert_prop_nonoverlap_fb: assert property (@(posedge clk) in #=# in);
  assert_prop_accept_on: assert property (@(posedge clk) accept_on (in) in);
  assert_prop_reject_on: assert property (@(posedge clk) reject_on (in) in);
  assert_prop_sync_accept_on: assert property (@(posedge clk) sync_accept_on (in) in);
  assert_prop_sync_reject_on: assert property (@(posedge clk) sync_reject_on (in) in);
  assert_prop_weak: assert property (@(posedge clk) weak(in));
  cover_prop_strong: cover property (@(posedge clk) strong(in));

  int a;
  int ao;

  // verilator lint_off CASTCONST
  initial begin : assert_intrinsic
    $cast(ao, a);
  end

  restrict property (@(posedge clk) ##1 a[0]);

  // Covergroup constructs - exercise AstCovergroup, AstCoverpoint, AstCoverBin, AstCoverCross
  logic [2:0] cg_sig;
  logic [1:0] cg_sig2;

  // Basic covergroup: value bins, default bin, ignore_bins, illegal_bins, options
  covergroup cg_basic;
    option.per_instance = 1;
    option.weight = 2;
    type_option.weight = 3;
    cp_sig: coverpoint cg_sig {
      bins low    = {[0:3]} iff (cg_sig2[0]);
      bins high   = {[4:6]};
      bins multi  = {0, 1, 2};   // multiple values in one bins (exercises EmitV range loop)
      bins sized[2] = {[0:5], 7};  // sized array of bins (exercises EmitV array size)
      wildcard bins wild[] = {3'b01?};  // wildcard array of bins (exercises EmitV wildcard)
      bins filtered[] = {[0:7]} with (item % 2 == 0);  // 'with' filter of a range list
      bins named = cp_sig with (item > 5);  // 'with' filter of the coverpoint's values
      bins dflt   = default;
      ignore_bins ign = {7};
      illegal_bins ill = {5};
    }
    // Coverpoint with per-coverpoint option but no explicit bins
    cp_options: coverpoint cg_sig2 {
      option.at_least = 2;
      option.weight = 4;
      type_option.weight = 5;
    }
  endgroup

  // Clocking block output
  logic cb_out;
  clocking cb_drv @(posedge clk);
    output cb_out;
  endclocking

  // Covergroup with clocking event
  covergroup cg_clocked @(posedge clk);
    cp_cyc: coverpoint cg_sig;
  endgroup

  // Covergroup with transition bins
  covergroup cg_trans;
    cp_t: coverpoint cg_sig {
      bins t01  = (3'b000 => 3'b001);
      bins t12  = (3'b001 => 3'b010);
      bins talt = (3'b010 => 3'b011), (3'b100 => 3'b101);  // multiple transition sets
      // Repetition exercises the VTransRepType formatting.
      bins trep = (3'b000 => 3'b001 [->2]);
      bins trng = (3'b000 [*2:3]);  // repetition range
      bins tarr[] = (3'b000 => 3'b001), (3'b001 => 3'b010);  // array transition bins -> m_isArray
    }
  endgroup

  // Covergroup with both-open and default range lists
  covergroup cg_open_default;
    open_both: coverpoint cg_sig {
      bins all[] = {[$ : $]};
    }
    defaults: coverpoint cg_sig {
      bins remaining[] = default;
    }
    illegal_defaults: coverpoint cg_sig {
      bins zero = {0};
      illegal_bins remaining = default iff (cg_sig2[1]);
    }
  endgroup

  // Covergroup with array transitions and an array-valued set expression.
  int cg_set_values[$] = '{1, 2};
  covergroup cg_forms with function sample (bit [3:0] value);
    cp: coverpoint value {
      bins lists[] = (1, 2 => 3, 4);
      ignore_bins ignored_array[] = (7 => 8);
      illegal_bins illegal_array[] = (11 => 12);
      bins selected[] = cg_set_values;
    }
  endgroup

  // Covergroup with cross coverage
  covergroup cg_cross;
    cp_x: coverpoint cg_sig {
      bins x0 = {(0)};
      bins x1 = {1};
    }
    cp_y: coverpoint cg_sig2 {
      bins y0 = {0};
      bins y1 = {1};
    }
    cx: cross cp_x, cp_y iff (cg_sig[0] == cg_sig2[0]);
    cx_select: cross cp_x, cp_y{
      option.weight = 2;
      bins entire = cx_select;
      bins plain = binsof (cp_x);
      bins named = binsof (cp_x.x0);
      bins filtered = binsof (cp_x) intersect {0, [1 : 2]};
      bins lower = binsof (cp_x) intersect {[$ : 0]};
      bins upper = binsof (cp_x) intersect {[1 : $]};
      bins negated = !binsof (cp_x.x0);
      bins complemented = !binsof (cp_x) intersect {0};
      bins either = binsof (cp_x.x0) || binsof (cp_y.y0);
      bins both = binsof (cp_x.x1) && binsof (cp_y.y1) iff (cg_sig[1]);
      bins grouped = (binsof (cp_x.x0) || binsof (cp_y.y0)) && !binsof (cp_x.x1);
      bins paired = binsof (cp_x) with (cp_x != 0 && cp_y == 0);  // 'with' filter of bin tuples
      bins counted = binsof (cp_x) with (cp_x != 0) matches 2;  // Of 2 value tuples
      bins every = cx_select with (cp_y == 0) matches $;  // Of all value tuples
      ignore_bins ignored = binsof (cp_x.x0) iff (cg_sig[0]);
      illegal_bins forbidden = binsof (cp_y.y1);
    }
  endgroup

  covergroup cg_live_cross;
    option.auto_bin_max = 4;
    cp_x: coverpoint cg_sig {
      ignore_bins removed = {0};
    }
    cp_y: coverpoint cg_sig2;
    cx: cross cp_x, cp_y{
      bins all = cx;
    }
  endgroup

  cg_basic   cg_basic_inst   = new;
  cg_clocked cg_clocked_inst = new;
  cg_trans   cg_trans_inst   = new;
  cg_cross   cg_cross_inst   = new;
  cg_live_cross cg_live_cross_inst = new;

  initial begin
    Cls obj;
    obj = new;
    obj.delay_caller();
    if (obj.extf() != 7) $stop;
    vder = new;
    if (vder.randomize() != 1) $stop;
  end
  initial begin
    IfcRng ifc;
    ImplRng impl;
    string state;
    impl = new;
    ifc = impl;
    state = ifc.get_randstate();
    ifc.set_randstate(state);
  end
  escapes escapes();
  pgm_reactive pgm_reactive();

  class ProcessKiller;
    function new(std::process victim);
      kill_virtual(victim);
    endfunction
    virtual function void kill_virtual(std::process victim);
      victim.kill();
    endfunction
  endclass

  initial begin
    ProcessKiller killer;
    killer = new(process::self());
  end

  initial begin
    fork
      begin
        automatic int snapshot = 1;
        #1;
        $display("fork snapshot %0d", snapshot);
      end
    join_none
  end

  // Exercise source replication and the different return routes on a written input.
  wire dump_net = clk ? in : 1'bz;
  dump_value_input dump_return (.p({dump_net}), .value(in));
  dump_value_input dump_value (.p({1{in}}), .value(in));
  wire dump_forced_net;
  wire [1:0] dump_force_bus = {clk, in};
  dump_forced_inout dump_forced (.p(dump_forced_net));
  // Input ports written by their module sharing a net, the net driven by each
  emitv_shared_dut emitv_shared_d (.req());
  assign emitv_shared_d.ha.i.vld = 2'b01;
  dump_forced_inout dump_selected (.p(dump_force_bus[1]));
  dump_forced_inout dump_open (.p());
  initial force dump_forced.p = 1'b0;

  assert property (@(posedge clk) first_match(in ##[1:$] sum[0]) ##1 in);

  initial disable assert_observed_deferred_immediate;

  initial begin
    string repl;
    repl = {sum{"x"}};  // AstReplicateN
  end

  program p_nested;
    initial $display("nested");
  endprogram

  // Typedef of an anonymous unpacked struct with an unpacked dimension
  typedef struct {
    logic [3:0] a;
  } uarr_t[2];
  uarr_t uarr;

  function automatic int read_cref(const ref int e);
    return e;
  endfunction
  function automatic int read_cref_of(const ref int ca[string]);
    return read_cref(ca["k"]);
  endfunction

  // Events guarded by iff, with and without an edge
  int ev_iff_n;
  always @(posedge clk iff in) ev_iff_n <= ev_iff_n + 1;
  int ev_iff_m;
  always @(ev_iff_n iff (ev_iff_n > 2)) ev_iff_m = ev_iff_n;

  // Bit-stream conversions: unpacking into a left stream of a dynamic array, and packing an
  // unpacked array
  bit [3:0] ev_ud[];
  int ev_pa[2];
  logic [63:0] ev_pw;
  typedef logic [63:0] ev_w_t;
  initial begin
    {<<3{ev_ud}} = q;
    ev_pw = ev_w_t'(ev_pa);
    ev_pw = ev_w_t'(q);
  end

  // A dynamic array's keyed initializer of new[], sized by new[] or by its largest index
  int ev_dn[];
  int ev_nn = 2;
  initial begin
    ev_dn = new[ev_nn]('{0: 7, default: 1});
    ev_dn = new[ev_nn + 1]('{0: 7, default: 1});
    ev_dn = new[2]('{1: 7, default: 1});
    ev_dn = new[0]('{default: 42});
    ev_dn = new[2]('{1: 7});
    ev_dn = new[32'bx]('{default: 42});
    ev_dn = new[32'bx]('{0: 7, default: 42});
  end

  // Associative patterns with only a default and with a key and a default, and a wildcard array
  // of an unpacked type
  int ev_aa[string];
  int ev_wd[*];
  typedef int ev_e2_t[2];
  ev_e2_t ev_w2[*];
  initial begin
    ev_aa = '{default: 4};
    ev_wd = '{1: 5, default: 6};
  end
endmodule

module param_mod #(
    parameter type PT = int,
    parameter int PW = 4
) (
    input PT pin,
    output logic [PW-1:0] pout
);
  typedef PT pt_alias_t;
  pt_alias_t pt_var;
  assign pt_var = pin;
  assign pout = PW'(pt_var);
endmodule

module sub(input logic clk);
  logic [7:0] xr_vec;
  if (1) begin : sub_gen
    typedef enum logic [1:0] {SUB_A, SUB_B} sub_e;
  end
  task inc(input int i, output int o);
    o = {1'b0, i[31:1]} + 32'd1;
  endtask
  function int f(input int v);
    if (v == 0) return 33;
    return {31'd0, v[2]} + 32'd1;
  endfunction
  real r;
  logic [2:0] up_pm;
  assign up_pm = pm.pout;  // Upwards reference
endmodule

module defparam_gen;
  // verilator lint_off DEFPARAM
  // A defparam path starting with a generate block, that without it names 'dpg.n'
  defparam_leaf n();
  if (1) begin : dpg
    defparam_leaf n();
  end
  defparam dpg.n.P = 2;
  // A select through generate blocks of the same name, from outside the scope
  for (genvar i = 0; i < 2; ++i) begin : dpl
    if (i == 0) begin : alt
      defparam_leaf n();
    end else begin : alt
      defparam_leaf n();
    end
  end
  defparam_cfg dpc();
  // verilator lint_on DEFPARAM
endmodule

module defparam_cfg;
  // verilator lint_off DEFPARAM
  defparam $root.t.dpg.dpl[1].alt.n.P = 3;
  defparam $root.t.dpg.n.P = 4;
  // verilator lint_on DEFPARAM
endmodule

module defparam_leaf;
  parameter P = 1;
endmodule

interface noparens_if;
  function automatic int value();
    return 3;
  endfunction
endinterface

module noparens_call;
  noparens_if i ();
  int v;
  initial v = i.value;
endmodule

module seq_event(input logic clk);
  bit a, b, c;
  sequence sq;
    @(posedge clk) a ##1 b ##1 c;
  endsequence
  initial begin
    @sq;
  end
endmodule

program pgm_reactive;
  initial #1;
endprogram

bind t Iface bound_iface (.clk(clk));
bind t.sub Iface path_bound_iface (.clk(clk));

// In the compilation-unit package, unlike the variable \$unit in module escapes
typedef enum {UNIT_A, UNIT_B} unit_e;

// Same name as module escapes, both keep it when emitted
package escapes;
  typedef enum {ESC_A, ESC_B} esc_e;
endpackage

// Escaped names in each kind of declaration and reference
package \esc.pkg ;
  localparam int \esc.lp = 1;
endpackage

interface \esc.ifc ;
  logic \sig.i ;
  modport \mp.m (input \sig.i );
endinterface

module \esc.sub (
    \esc.ifc .\mp.m \port.p
);
  logic \sub.sig ;
  assign \sub.sig = \port.p .\sig.i ;
  task \t.s ;
  endtask
endmodule

module \esc.gen (
    interface \port.g
);
  logic \gen.sig ;
  assign \gen.sig = \port.g .\sig.i ;
endmodule

class \Cls.c #(
    type \T.t = int,
    int \P.p = 1
);
  \T.t \m.m ;
  task \t.k (int \a.a );
    \m.m = \T.t '(\a.a + \P.p );
  endtask
endclass

module escapes;
  // System function name of a DPI import, called as written
  import "DPI-C" esc_dpi = function int \$esc_dpi (int \i.n );
  export "DPI-C" esc_exp = function \f.e ;
  typedef enum {\E.a , \E.b } \esc.e ;
  typedef struct {logic \m.x ;} \st.s ;
  logic \escaped.sig ;
  logic \input ;
  logic dollar$sig;
  logic \$unit ;
  logic \par) ;
  // A C++ keyword that is not a SystemVerilog keyword
  logic bool;
  escapes::esc_e esc_enum = escapes::ESC_B;
  unit_e esc_unit_enum = $unit::UNIT_B;
  \esc.e esc_e_var = \E.b ;
  \st.s esc_st;
  \Cls.c #(.\T.t (byte), .\P.p (2)) esc_cls;
  byte esc_mem;
  int esc_q[$];
  int esc_dpi_out;
  \esc.ifc \i.f ();
  \esc.sub \u.s (.\port.p (\i.f .\mp.m ));
  \esc.gen \u.g (.\port.g (\i.f .\mp.m ));
  function int \f.e ();
    \f.e = 1;
  endfunction
  // Sets no result, so the handle in the variable for it is reset to null
  function automatic Cls no_result(output Cls obj);
    obj = null;
  endfunction
  initial begin
    automatic Cls obj;
    obj = no_result(obj);
  end
  assign \escaped.sig = \input ;
  assign dollar$sig = \input ;
  assign \$unit = \input ;
  assign \par) = \input ;
  if (1) begin
    logic unnamed_gen;
  end
  if (1) begin : \gen.g
    logic gen_sig;
  end
  initial esc_dpi_out = $esc_dpi(1);
  initial begin : \blk.b}
    esc_e_var = \E.a ;
    esc_cls = new;
    esc_cls.\t.k (.\a.a (\f.e ()));
    esc_mem = esc_cls.\m.m ;
    \u.s .\t.s ();
    esc_q = esc_q.find(\it.x ) with (\it.x > 0);
    fork : \frk.f
      esc_st.\m.x = \u.s .\sub.sig ;
    join
  end
  covergroup \cg.g ;
    \cp.c : coverpoint esc_dpi_out {
      bins \b.b = {1};
    }
    \cp.d : coverpoint esc_dpi_out {
      bins \d.b = {0};
    }
    \cx.x : cross \cp.c , \cp.d {
      bins \cb.b = binsof (\cp.c .\b.b );
    }
  endgroup
  \cg.g \cg.i = new;
  task automatic nba_handle(Cls c);
    c.member <= 1;
  endtask
endmodule

package p;
  logic pkgvar;
  function automatic int ident(int value);
    return value;
  endfunction
  function automatic int uses_const_func();
    logic [ident(2)-1:0] v;
    return $bits(v);
  endfunction
  class PCls #(
      int N = 1
  );
  endclass
endpackage

class ClsParamExt extends ClsParam #(bit, 2);
endclass

class ClsLocalBase #(
    int N = 1
);
  local int p;
endclass

class ClsLocalUser extends ClsLocalBase #(2);
  p::PCls #(3) pcls;
endclass

function int rand_reduce(Cls obj);
  return obj.randomize() with { rarray.sum() with (item + rmember1) > 0; };
endfunction

module dump_value_input(input wire p, input wire value);
endmodule

module dump_value_driver(output wire p, input wire value);
  assign p = value;
endmodule
bind dump_value_input dump_value_driver dump_driver (.p(p), .value(value));

class ClsSize;
  rand int rdyn[];
  constraint dyn_size {rdyn.size() == 2;}
endclass

function int rand_size(ClsSize obj);
  return obj.randomize();
endfunction

module dump_forced_inout(inout wire p);
  assign p = 1'b1;
endmodule

// The shared net's connections warn though its own warnings are off
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off UNOPTFLAT */
interface emitv_shared_ifc (
    input logic [1:0] vld
);
endinterface
/* verilator lint_on UNOPTFLAT */
/* verilator lint_on MULTIDRIVEN */
module emitv_shared_dut (
    input logic [1:0] req
);
endmodule
interface emitv_shared_ha;
  emitv_shared_ifc i (.vld(emitv_shared_dut.req));
endinterface
interface emitv_shared_hb;
  emitv_shared_ifc i (.vld(emitv_shared_dut.req));
endinterface
bind emitv_shared_dut emitv_shared_ha ha ();
bind emitv_shared_dut emitv_shared_hb hb ();

class ClsForkLocal;
  task automatic fork_local;
    int local_v;
    fork
      #1 local_v = 1;
    join_none
  endtask
endclass

`verilator_config
threads_group -module "sub"
