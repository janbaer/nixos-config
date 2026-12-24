#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf{
  mat4 qt_Matrix;float qt_Opacity;
  float t,open,spread,lid,amp,breath,form,brow;
  vec2 gaze;vec3 head;vec4 mouthPos,eyePos;
};
layout(binding=1) uniform sampler2D tex;
#define M mouthPos
#define E eyePos
vec4 T(vec2 p){vec2 u=p/vec2(263.,354.);if(u.x<0.||u.y<0.||u.x>1.||u.y>1.)return vec4(0.);return texture(tex,u);}
float sq(float x){return x*x;}
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);}
void main(){
  vec2 p=qt_TexCoord0*vec2(263.,354.);
  vec2 scr=p;
  p.y+=breath*smoothstep(200.,290.,p.y)*1.8;
  p.x=131.5+(p.x-131.5)/(1.+.008*breath*smoothstep(210.,290.,p.y));
  float hw=1.-smoothstep(188.,240.,p.y);
  vec2 piv=vec2(131.5,212.),r=p-piv;float a=head.z*hw;
  r=mat2(cos(a),sin(a),-sin(a),cos(a))*r;p=piv+r;
  vec2 f=(p-vec2(131.5,142.))/vec2(56.,66.);
  float dep=sqrt(max(0.,1.-dot(f,f)))+.35*exp(-sq((p.x-131.5)/8.)-sq((p.y-150.)/14.));
  p-=head.xy*(dep-.35)*hw;
  float hair=smoothstep(.85,1.25,length(f))*(1.-smoothstep(195.,225.,p.y));
  p+=hair*vec2(sin(t*1.1+p.y*.06),.6*cos(t*.9+p.x*.05))*1.1;
  p.y+=brow*2.2*exp(-sq((p.y-(E.z-18.))/7.))*smoothstep(44.,30.,abs(p.x-131.5));

  float inside=0.,edge=0.;vec3 mouth=vec3(0.);
  float dx=p.x-M.x;
  float my=exp(-sq((p.y-M.y)/13.));
  dx/=1.+spread*.2*my*exp(-sq(dx/26.));p.x=M.x+dx;
  float n=dx/M.z,line=M.y-1.6*n*n;
  float ap=open*10.5*pow(max(0.,1.-sq(n/.9)),.62);
  float jaw=open*5.5*exp(-sq(dx/36.));
  float d=p.y-line,top=-.2*ap,bot=.8*ap;
  if(d>bot){
    float s=d-bot;
    for(int i=0;i<7;i++)s=mix(s,max(0.,d-(bot*exp(-s/9.)+jaw*smoothstep(0.,15.,s)*(1.-smoothstep(M.w,M.w+34.,s)))),.8);
    p.y=line+s;
  }else if(d<top){
    float s=-d+top;
    for(int i=0;i<5;i++)s=max(0.,-d+top*exp(-s/6.));
    p.y=line-s;
  }else if(ap>.05){
    inside=smoothstep(0.,.7,min(d-top,bot-d))*smoothstep(.2,1.4,ap);
    float v=(d-top)/max(ap,.01);
    mouth=mix(vec3(.05,.07,.26),vec3(.13,.10,.40),v);
    float teeth=smoothstep(3.3,2.3,d-top)*smoothstep(.95,.5,abs(n));
    mouth=mix(mouth,vec3(.66,.84,1.)*(1.-.35*n*n),teeth*.85);
    float tongue=smoothstep(1.,.2,length(vec2(n/.55,(v-1.08)/.42)));
    mouth=mix(mouth,vec3(.42,.36,.80),tongue*.75);
    p.y=line;
  }

  float eye=0.;vec3 ec=vec3(0.);float lash=0.,clean=0.;
  for(int i=0;i<2;i++){
    float sg=i==0?-1.:1.,ex=i==0?E.x:E.y,u=(p.x-ex)/E.w,o=u*sg;
    if(abs(u)>1.25)continue;
    float cl=E.z-4.*pow(max(o,0.),1.8)-.7*pow(max(-o,0.),2.);
    float w=pow(max(0.,1.-u*u),.62),tp=cl-lid*8.2*w,yc=E.z-14.;
    float y=p.y;
    if(y<tp&&y>yc)p.y=yc+(y-yc)*(cl-yc)/(tp-yc);
    clean+=lid*smoothstep(-.3,1.2,y-cl)*smoothstep(9.,5.,y-cl)*smoothstep(1.2,.9,abs(u));
    if(y>=tp-.4&&y<=cl+.6&&lid>.03){
      eye=smoothstep(-.4,.4,y-tp)*smoothstep(.6,-.3,y-cl)*smoothstep(.02,.2,w*lid);
      vec2 c=vec2(ex+gaze.x-.4*sg,E.z-4.4+gaze.y);float q=length(vec2(p.x,y)-c);
      float an=atan(y-c.y,p.x-c.x);
      ec=mix(vec3(.60,.78,.98),vec3(.80,.93,1.),smoothstep(0.,5.,y-tp))*(1.-.35*u*u);
      vec3 ir=mix(vec3(.45,1.,1.),vec3(.10,.38,.86),smoothstep(1.6,4.6,q))*(.85+.2*sin(an*17.)*sin(an*7.));
      ir=mix(ir,vec3(.05,.12,.42),smoothstep(3.9,4.8,q));
      ec=mix(ec,ir*(1.+.35*amp),smoothstep(5.,4.4,q));
      ec=mix(ec,vec3(.02,.04,.18),smoothstep(2.1,1.6,q));
      ec+=smoothstep(1.3,.5,length(vec2(p.x,y)-c-vec2(-1.5,-1.7)));
      ec*=mix(.45,1.,smoothstep(0.,2.6,y-tp));
    }
    lash+=lid*smoothstep(1.5+.5*o,.3,abs(y-tp+.4))*smoothstep(1.12,.9,abs(u));
  }
  vec4 c=T(p);
  c=mix(c,T(p+vec2(0.,8.)),clamp(clean,0.,1.)*.9);
  c.rgb=mix(c.rgb,ec,eye);
  c.rgb=mix(c.rgb,vec3(.05,.10,.34),clamp(lash,0.,1.)*.85);
  c.rgb=mix(c.rgb,mouth,inside);
  float lum=dot(c.rgb,vec3(.3,.5,.2)),li=smoothstep(.55,.95,lum)*(1.-eye)*(1.-inside);
  float body=smoothstep(200.,235.,scr.y);
  float run=pow(.5+.5*sin(length(scr-vec2(131.5,330.))*.085-t*4.),6.);
  c.rgb+=c.a*li*vec3(.35,.6,.8)*(run*body*(.25+amp)+.12*amp);
  c.rgb*=1.+.10*amp+.02*sin(t*1.7);
  c.rgb+=c.a*.05*smoothstep(3.,0.,abs(scr.y-mod(t*46.,520.)));
  float g=noise(scr*.16)*.6+noise(scr*.5)*.25+(1.-scr.y/354.)*.25;
  float k=smoothstep(g-.06,g+.06,form*1.25);
  float rim=k*(1.-k)*4.;
  c=c*mix(.10+.05*sin(scr.y*2.4),1.,k);c.rgb+=rim*c.a*vec3(.3,.9,1.)*.9;
  fragColor=vec4(min(c.rgb,vec3(c.a)),c.a)*(1.-smoothstep(.82,.99,qt_TexCoord0.y))*qt_Opacity;
}
