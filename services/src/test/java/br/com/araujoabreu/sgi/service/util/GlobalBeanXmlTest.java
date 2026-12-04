package br.com.araujoabreu.sgi.service.util;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import br.com.araujoabreu.sgi.webservices.soawebservices.Credenciais;
import br.com.araujoabreu.sgi.webservices.soawebservices.pessoafisica_nfe.PessoaFisicaNFe;
import br.com.araujoabreu.sgi.webservices.soawebservices.pessoajuridica_nfe.PessoaJuridicaNFe;

/**
 * A consulta de CPF e CNPJ grava o envio e o retorno em XML pelo JAXB, mesmo quando o serviço
 * externo falha. O JAXB saiu do JDK no Java 11: sem uma implementação no classpath, a conversão
 * lança {@code JAXBException} e a consulta responde 500 (T-053).
 */
public class GlobalBeanXmlTest {

	@Test
	public void retornoComErroDaConsultaDeCpfVaiEVoltaDoXml() throws Exception {
		PessoaFisicaNFe retorno = new PessoaFisicaNFe();
		retorno.setStatus(false);
		retorno.setMensagem("Consulta sem resposta: é só um teste");

		String xml = GlobalBean.converterObjetoParaXML(retorno);
		assertTrue(xml, xml.contains("<PessoaFisicaNFeResult>"));

		PessoaFisicaNFe lido = (PessoaFisicaNFe) GlobalBean.converterXMLParaObjecto(PessoaFisicaNFe.class, xml);
		assertFalse(lido.isStatus());
		assertEquals("Consulta sem resposta: é só um teste", lido.getMensagem());
	}

	@Test
	public void retornoComErroDaConsultaDeCnpjVaiEVoltaDoXml() throws Exception {
		PessoaJuridicaNFe retorno = new PessoaJuridicaNFe();
		retorno.setStatus(false);
		retorno.setMensagem("sem resposta");

		String xml = GlobalBean.converterObjetoParaXML(retorno);
		PessoaJuridicaNFe lido = (PessoaJuridicaNFe) GlobalBean.converterXMLParaObjecto(PessoaJuridicaNFe.class, xml);
		assertFalse(lido.isStatus());
		assertEquals("sem resposta", lido.getMensagem());
	}

	@Test
	public void credenciaisDoEnvioViramXml() throws Exception {
		String xml = GlobalBean.converterObjetoParaXML(new Credenciais("", "", "123.456.789-09"));
		assertTrue(xml, xml.contains("123.456.789-09"));
	}
}
