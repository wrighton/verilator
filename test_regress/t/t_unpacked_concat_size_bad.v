// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unpacked array concatenation of a queue copied to a fixed-size array must have its size,
// also where the array is not read (IEEE 1800-2023 7.6). Each copy's queue is one element short
// only when the plusarg naming the copy is given, so each run reports one copy; without a
// plusarg every size matches.
module t;
  typedef int q_t[$];

  function automatic q_t make(string name);
    make = '{1};
    if (!$test$plusargs(name)) make.push_back(2);
  endfunction

  q_t otherQ = make("init_other");
  q_t onlyQ = make("init_only");
  q_t combQ = make("comb");
  q_t taskQ = make("task");
  q_t assignQ = make("assign");
  q_t sliceAssignQ = make("slice_assign");
  q_t sliceOnlyQ = make("slice_init_only");
  q_t sliceIndexQ = make("slice_index");
  q_t returnQ = make("return");
  q_t argQ = make("arg");
  q_t forceFuncQ = make("force_func");
  q_t afterForceQ = make("after_force");
  q_t readQ = make("read");
  int dstOther[2];
  int dstOnly[2];
  int dstComb[2];
  int dstTask[2];
  int dstAssign[2];
  int dstSliceAssign[4];
  int dstSliceOnly[4];
  int dstSliceIndex[2][4];
  int dstForceFunc;
  int dstRead[2];
  initial dstOnly = {onlyQ};
  always_comb dstComb = {combQ};
  assign dstAssign = {assignQ};
  assign dstSliceAssign[1:2] = {sliceAssignQ};
  initial dstSliceOnly[0:1] = {sliceOnlyQ};
  // The size is checked before the index selecting the slice's array is evaluated
  function automatic int sliceRow();
    $write("Index evaluated\n");
    return 1;
  endfunction
  initial if ($test$plusargs("slice_index")) dstSliceIndex[sliceRow()][0:1] = {sliceIndexQ};
  task automatic taskCopy();
    dstTask = {taskQ};
  endtask
  typedef int fixed_t[2];
  function automatic fixed_t returnCopy();
    return {returnQ};
  endfunction
  function automatic int argIgnored(fixed_t a);
    return 0;
  endfunction

  initial begin
    dstOther = {otherQ};
    taskCopy();
    void'(returnCopy());
    void'(argIgnored({argQ}));
    dstRead = {readQ};
    `checkd(dstRead[0], 1);
    // Copies after a force, and in a function called from a force's value
    force dstForceFunc = forcedLater();
    void'(argIgnored({afterForceQ}));
    #1;
    `checkd(dstForceFunc, 3);
    release dstForceFunc;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Declared after the force calling it, which widths it from the force's value
  function automatic int forcedLater();
    void'(argIgnored({forceFuncQ}));
    return 3;
  endfunction
endmodule
