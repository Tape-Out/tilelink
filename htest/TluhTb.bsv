package TluhTb;

import TilelinkCfg::*;
import StmtFSM::*;
import Vector::*;
import MemIf::*;
import Tilelink::*;
import TilelinkUh::*;

(* synthesize *)
module mkTluhTb(Empty);
  Vector#(16, Reg#(Bit#(DW))) mem <- replicateM(mkReg(0));
  Reg#(Bool)         rspV <- mkReg(False);
  Reg#(MemRsp#(DW, 4)) rspR <- mkReg(unpack(0));
  Wire#(Bool)          inV <- mkDWire(False);
  Wire#(MemReq#(AW, DW, 4)) inR <- mkDWire(unpack(0));

  rule mem_step;
    if (inV) begin
      Bit#(AW) idx = inR.addr >> valueOf(TLog#(TDiv#(DW, 8)));
      Bool oob = idx >= 16;
      Bit#(4) idx4 = truncate(idx);
      if (inR.write && !oob) mem[idx4] <= inR.wdata;
      rspV <= True;
      rspR <= MemRsp { rdata: oob ? 0 : mem[idx4], err: oob, last: inR.last, id: inR.id, excl: False };
    end else begin
      rspV <= False;
    end
  endrule

  MemTarget#(AW, DW, 4) memT = interface MemTarget;
    method Action req(Bool valid, MemReq#(AW, DW, 4) r);
      inV <= valid;
      inR <= r;
    endmethod
    method Bool ready = True;
    method Bool rspValid = rspV;
    method MemRsp#(DW, 4) rsp = rspR;
  endinterface;

  TluhSlavePins#(AW, DW, 4) tl <- mkTluhBindT(memT);

  Reg#(Bool)              av   <- mkReg(False);
  Reg#(Bit#(3))           aop  <- mkReg(0);
  Reg#(Bit#(3))           apar <- mkReg(0);
  Reg#(Bit#(4))           asz  <- mkReg(0);
  Reg#(Bit#(AW))          aadr <- mkReg(0);
  Reg#(Bit#(DW))          adat <- mkReg(0);
  Reg#(Bool)              drdy <- mkReg(True);
  Reg#(Bool)              bad  <- mkReg(False);
  Reg#(Bit#(4))           i    <- mkReg(0);
  Reg#(Bit#(DW))          got  <- mkReg(0);
  Reg#(Bool)              gotDen <- mkReg(False);
  Reg#(Bool)              gotCor <- mkReg(False);

  rule drive_tl;
    tl.a_in(av, aop, apar, asz, 4'h5, aadr, '1, adat, False);
    tl.d_in(drdy);
  endrule

  rule cap_d (tl.d_valid && drdy);
    got <= tl.d_data;
    gotDen <= tl.d_denied;
    gotCor <= tl.d_corrupt;
  endrule

  Bit#(4) logBeat = fromInteger(valueOf(TLog#(TDiv#(DW, 8))));
  Bit#(AW) stepBytes = 1 << logBeat;

  function Stmt sendA(Bit#(3) op, Bit#(3) pm, Bit#(4) sz, Bit#(AW) adr, Bit#(DW) dat);
    return (seq
      action av <= True; aop <= op; apar <= pm; asz <= sz; aadr <= adr; adat <= dat; endaction
      await(tl.a_ready);
      action av <= False; endaction
    endseq);
  endfunction

  function Stmt waitD();
    return (seq
      await(tl.d_valid);
    endseq);
  endfunction

  Stmt test = seq
    // 1. 4-beat PutFull burst + 4-beat Get burst
    for (i <= 0; i < 4; i <= i + 1)
      sendA(opPutFull, 0, logBeat + 2, 0, zeroExtend(i) + 'hC0);
    waitD();
    if (gotDen) action $display("FAIL PutFull burst denied"); bad <= True; endaction

    sendA(opGet, 0, logBeat + 2, 0, 0);
    for (i <= 0; i < 4; i <= i + 1) seq
      waitD();
      action
        Bit#(DW) exp = zeroExtend(i) + 'hC0;
        if (got != exp || gotDen) begin
          $display("FAIL Get burst %0d got=%08h want=%08h den=%0d", i, got, exp, gotDen);
          bad <= True;
        end
      endaction
    endseq

    // 2. ArithmeticData ADD (mem[0] == 0xC0 -> +0x10 = 0xD0, returns old 0xC0)
    sendA(opArith, 3'd4, logBeat, 0, 'h10);
    waitD();
    if (got != 'hC0 || gotDen) action $display("FAIL AMO ADD old=%08h", got); bad <= True; endaction

    // 3. LogicalData XOR (mem[0] == 0xD0 -> ^0xFF = 0x2F, returns old 0xD0)
    sendA(opLogic, 3'd0, logBeat, 0, 'hFF);
    waitD();
    if (got != 'hD0 || gotDen) action $display("FAIL AMO XOR old=%08h", got); bad <= True; endaction

    // 4. LogicalData SWAP (mem[0] == 0x2F -> 0x77, returns old 0x2F)
    sendA(opLogic, 3'd3, logBeat, 0, 'h77);
    waitD();
    if (got != 'h2F || gotDen) action $display("FAIL AMO SWAP old=%08h", got); bad <= True; endaction

    sendA(opGet, 0, logBeat, 0, 0);
    waitD();
    if (got != 'h77) action $display("FAIL final Get got=%08h want 77", got); bad <= True; endaction

    // 5. OOB Get denied + corrupt
    sendA(opGet, 0, logBeat, 16 * stepBytes, 0);
    waitD();
    if (!gotDen || !gotCor) action $display("FAIL OOB Get den=%0d cor=%0d", gotDen, gotCor); bad <= True; endaction

    action
      if (bad) $display("FAILED");
      else $display("PASS tluh: 4-beat PutFull/Get bursts, AMO ADD/XOR/SWAP, and OOB denied+corrupt passed");
      $finish(bad ? 1 : 0);
    endaction
  endseq;

  FSM fsm <- mkFSM(test);
  Reg#(Bool) go <- mkReg(False);
  Reg#(UInt#(16)) tick <- mkReg(0);
  rule start (!go); go <= True; fsm.start; endrule
  rule wdt;
    tick <= tick + 1;
    if (tick > 5000) begin $display("TIMEOUT"); $finish(1); end
  endrule
endmodule

endpackage
