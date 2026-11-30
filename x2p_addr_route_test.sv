`ifndef X2P_ADDR_ROUTE_TEST_SV
`define X2P_ADDR_ROUTE_TEST_SV

class x2p_addr_route_test extends x2p_directed_test_base;
  `uvm_component_utils(x2p_addr_route_test)

  function new(string name = "x2p_addr_route_test", uvm_component parent = null);
    super.new(name, parent);
    expected_axi = 192;
    expected_apb = 192;
  endfunction

  virtual task run_sequence();
    x2p_addr_route_seq seq;
    seq = x2p_addr_route_seq::type_id::create("seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);
  endtask
endclass

`endif
